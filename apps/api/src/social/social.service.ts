import {
  ConflictException,
  Injectable,
  NotFoundException,
} from "@nestjs/common";
import { InjectRepository } from "@nestjs/typeorm";
import { DataSource, EntityManager, Repository } from "typeorm";
import { AuditService } from "../audit/audit.service";
import { AUDIT_ACTIONS, FRIEND_AUDIT_ACTIONS } from "../audit/audit-actions";
import type { ClientMetadata } from "../common/request/client-metadata";
import { UserEntity } from "../auth/entities/user.entity";
import { BlockEntity } from "./entities/block.entity";
import { FriendshipEntity } from "./entities/friendship.entity";
import { PreferenceEntity } from "./entities/preference.entity";
import { ProfileEntity } from "./entities/profile.entity";
import type { ProfilePatchDto, PreferenceDto } from "./social.dto";
import { lockUsers } from "../common/database/lock-users";
import { DeviceControlGrantEntity } from "../control/entities/control.entity";
import { VoteOutboxEntity } from "../vote-events/entities/vote-event.entity";

type Viewer = "owner" | "friend" | "stranger" | "anonymous" | "blocked";

@Injectable()
export class SocialService {
  constructor(
    private readonly dataSource: DataSource,
    private readonly audit: AuditService,
    @InjectRepository(UserEntity)
    private readonly users: Repository<UserEntity>,
    @InjectRepository(ProfileEntity)
    private readonly profiles: Repository<ProfileEntity>,
    @InjectRepository(FriendshipEntity)
    private readonly friendships: Repository<FriendshipEntity>,
    @InjectRepository(BlockEntity)
    private readonly blocks: Repository<BlockEntity>,
    @InjectRepository(PreferenceEntity)
    private readonly preferences: Repository<PreferenceEntity>,
  ) {}

  async profile(
    targetId: string,
    viewerId: string | null,
  ): Promise<Record<string, unknown>> {
    const target = await this.users.findOneBy({ id: targetId });
    if (!target)
      throw new NotFoundException({
        code: "PROFILE_NOT_FOUND",
        message: "Profile not found.",
      });
    const relationship = viewerId
      ? await this.viewerState(viewerId, targetId)
      : "anonymous";
    if (relationship === "blocked")
      throw new NotFoundException({
        code: "PROFILE_NOT_FOUND",
        message: "Profile not found.",
      });
    const profile = await this.profileRow(targetId);
    const result: Record<string, unknown> = {
      id: target.id,
      public: {
        displayName: profile.publicDisplayName,
        bio: profile.publicBio,
      },
    };
    if (relationship === "owner" || relationship === "friend") {
      result.friends = { note: profile.friendsNote };
    }
    if (relationship === "owner") {
      result.private = { note: profile.privateNote, email: target.email };
    }
    return result;
  }

  async updateProfile(
    userId: string,
    input: ProfilePatchDto,
    client: ClientMetadata,
  ): Promise<Record<string, unknown>> {
    const profile = await this.profileRow(userId);
    if (input.publicDisplayName !== undefined)
      profile.publicDisplayName = input.publicDisplayName.trim();
    if (input.publicBio !== undefined)
      profile.publicBio = input.publicBio.trim();
    if (input.friendsNote !== undefined)
      profile.friendsNote = input.friendsNote.trim();
    if (input.privateNote !== undefined)
      profile.privateNote = input.privateNote.trim();
    await this.profiles.save(profile);
    await this.audit.record({
      actorUserId: userId,
      action: AUDIT_ACTIONS.ProfileUpdate,
      outcome: "success",
      client,
    });
    return this.profile(userId, userId);
  }

  async search(
    q: string,
    viewerId: string,
    client: ClientMetadata,
  ): Promise<Record<string, unknown>[]> {
    const term = `%${q.trim().toLowerCase()}%`;
    const rows = await this.users
      .createQueryBuilder("u")
      .leftJoin(ProfileEntity, "p", "p.user_id = u.id")
      .where(
        "(LOWER(COALESCE(p.public_display_name, '')) LIKE :term OR LOWER(COALESCE(p.public_bio, '')) LIKE :term)",
        { term },
      )
      .andWhere("u.id <> :viewerId", { viewerId })
      .take(50)
      .getMany();
    const result: Record<string, unknown>[] = [];
    for (const user of rows) {
      if ((await this.viewerState(viewerId, user.id)) === "blocked") continue;
      result.push({
        id: user.id,
        public: (await this.profile(user.id, viewerId)).public,
      });
    }
    await this.audit.record({
      actorUserId: viewerId,
      action: AUDIT_ACTIONS.ProfileSearch,
      outcome: "success",
      client,
    });
    return result;
  }

  async friendAction(
    userId: string,
    targetId: string,
    action: "request" | "accept" | "reject" | "cancel" | "remove",
    client: ClientMetadata,
  ): Promise<void> {
    if (userId === targetId)
      throw new ConflictException({
        code: "SELF_RELATIONSHIP",
        message: "A user cannot be their own friend.",
      });
    await this.dataSource.transaction(async (manager) => {
      const users = manager.getRepository(UserEntity);
      if (!(await users.existsBy({ id: targetId })))
        throw new NotFoundException({
          code: "USER_NOT_FOUND",
          message: "User not found.",
        });
      await lockUsers(manager, userId, targetId);
      if (
        await manager.getRepository(BlockEntity).exists({
          where: [
            { blockerId: userId, blockedId: targetId },
            { blockerId: targetId, blockedId: userId },
          ],
        })
      ) {
        throw new ConflictException({
          code: "BLOCKED_RELATIONSHIP",
          message: "This relationship is unavailable.",
        });
      }
      const { a, b } = this.pair(userId, targetId);
      const repository = manager.getRepository(FriendshipEntity);
      const row = await repository
        .createQueryBuilder("f")
        .setLock("pessimistic_write")
        .where("f.user_a_id = :a AND f.user_b_id = :b", { a, b })
        .getOne();
      if (action === "request") {
        if (row?.status === "accepted") return;
        if (row) {
          if (row.requesterId !== userId) row.status = "accepted";
          else return;
        } else
          await repository.save(
            repository.create({
              userAId: a,
              userBId: b,
              requesterId: userId,
              status: "pending",
            }),
          );
        if (row) await repository.save(row);
      } else if (!row)
        throw new NotFoundException({
          code: "RELATIONSHIP_NOT_FOUND",
          message: "Relationship not found.",
        });
      else if (action === "accept") {
        if (row.requesterId !== userId) row.status = "accepted";
        else
          throw new ConflictException({
            code: "NOT_RECIPIENT",
            message: "Only the recipient can accept this request.",
          });
        await repository.save(row);
      } else if (action === "reject") {
        if (row.status === "pending" && row.requesterId !== userId)
          await repository.remove(row);
        else
          throw new ConflictException({
            code: "RELATIONSHIP_ACTION_DENIED",
            message: "This relationship action is unavailable.",
          });
      } else if (action === "cancel") {
        if (row.status === "pending" && row.requesterId === userId)
          await repository.remove(row);
        else
          throw new ConflictException({
            code: "RELATIONSHIP_ACTION_DENIED",
            message: "This relationship action is unavailable.",
          });
      } else if (action === "remove") {
        if (row.status !== "accepted")
          throw new ConflictException({
            code: "RELATIONSHIP_ACTION_DENIED",
            message: "This relationship action is unavailable.",
          });
        await repository.remove(row);
        await this.enqueueControlAccessChanged(
          manager,
          userId,
          targetId,
          "friendship_removed",
        );
      }
      await this.audit.record({
        actorUserId: userId,
        action: FRIEND_AUDIT_ACTIONS[action],
        outcome: "success",
        client,
        manager,
      });
    });
  }

  async relationships(
    userId: string,
    direction: "incoming" | "outgoing" | "accepted",
  ): Promise<Record<string, unknown>[]> {
    const rows = await this.friendships
      .createQueryBuilder("f")
      .where(
        direction === "accepted"
          ? "(f.user_a_id = :userId OR f.user_b_id = :userId) AND f.status = 'accepted'"
          : "(f.user_a_id = :userId OR f.user_b_id = :userId) AND f.status = 'pending'",
        { userId },
      )
      .getMany();
    const filtered =
      direction === "accepted"
        ? rows
        : rows.filter((row) =>
            direction === "outgoing"
              ? row.requesterId === userId
              : row.requesterId !== userId,
          );
    return Promise.all(
      filtered.map(async (row) => ({
        relationshipId: row.id,
        otherUserId: row.userAId === userId ? row.userBId : row.userAId,
        user: await this.profile(
          row.userAId === userId ? row.userBId : row.userAId,
          userId,
        ),
        status: row.status,
      })),
    );
  }

  async block(
    userId: string,
    targetId: string,
    blocked: boolean,
    client: ClientMetadata,
  ): Promise<void> {
    if (userId === targetId)
      throw new ConflictException({
        code: "SELF_RELATIONSHIP",
        message: "A user cannot block themselves.",
      });
    await this.dataSource.transaction(async (manager) => {
      if (!(await manager.getRepository(UserEntity).existsBy({ id: targetId })))
        throw new NotFoundException({
          code: "USER_NOT_FOUND",
          message: "User not found.",
        });
      await lockUsers(manager, userId, targetId);
      const blockRepo = manager.getRepository(BlockEntity);
      if (blocked) {
        if (
          !(await blockRepo.exists({
            where: { blockerId: userId, blockedId: targetId },
          }))
        )
          await blockRepo.save(
            blockRepo.create({ blockerId: userId, blockedId: targetId }),
          );
        const { a, b } = this.pair(userId, targetId);
        await manager
          .getRepository(FriendshipEntity)
          .delete({ userAId: a, userBId: b });
        await this.enqueueControlAccessChanged(
          manager,
          userId,
          targetId,
          "blocked",
        );
      } else await blockRepo.delete({ blockerId: userId, blockedId: targetId });
      await this.audit.record({
        actorUserId: userId,
        action: blocked
          ? AUDIT_ACTIONS.FriendBlock
          : AUDIT_ACTIONS.FriendUnblock,
        outcome: "success",
        client,
        manager,
      });
    });
  }

  async listPreferences(userId: string): Promise<Record<string, string[]>> {
    const rows = await this.preferences.findBy({ userId });
    return this.group(rows);
  }

  async changePreference(
    userId: string,
    input: PreferenceDto,
    add: boolean,
    client: ClientMetadata,
  ): Promise<Record<string, string[]>> {
    const normalized = input.value.trim().toLocaleLowerCase();
    return this.dataSource.transaction(async (manager) => {
      await lockUsers(manager, userId);
      const repo = manager.getRepository(PreferenceEntity);
      if (add) {
        const exists = await repo.existsBy({
          userId,
          kind: input.kind,
          normalizedValue: normalized,
        });
        if (!exists && (await repo.countBy({ userId })) >= 100)
          throw new ConflictException({
            code: "PREFERENCE_LIMIT",
            message: "Preference limit reached.",
          });
        if (!exists)
          await repo.save(
            repo.create({
              userId,
              kind: input.kind,
              value: input.value.trim(),
              normalizedValue: normalized,
            }),
          );
      } else
        await repo.delete({
          userId,
          kind: input.kind,
          normalizedValue: normalized,
        });
      await this.audit.record({
        actorUserId: userId,
        action: add
          ? AUDIT_ACTIONS.PreferenceAdd
          : AUDIT_ACTIONS.PreferenceRemove,
        outcome: "success",
        client,
        metadata: { kind: input.kind },
        manager,
      });
      return this.group(await repo.findBy({ userId }));
    });
  }

  async discovery(userId: string): Promise<Record<string, unknown>[]> {
    const own = await this.preferences.findBy({ userId });
    const ownSet = new Set(own.map((p) => `${p.kind}:${p.normalizedValue}`));
    const users = await this.users.find({
      take: 100,
      order: { createdAt: "ASC" },
    });
    const result: Record<string, unknown>[] = [];
    for (const user of users) {
      if (
        user.id === userId ||
        (await this.viewerState(userId, user.id)) === "blocked"
      )
        continue;
      const theirs = await this.preferences.findBy({ userId: user.id });
      const shared = theirs.filter((p) =>
        ownSet.has(`${p.kind}:${p.normalizedValue}`),
      ).length;
      if (shared)
        result.push({
          id: user.id,
          public: (await this.profile(user.id, userId)).public,
          overlapScore: shared / Math.max(own.length, theirs.length),
          sharedCount: shared,
        });
    }
    return result.sort(
      (a, b) =>
        Number(b.overlapScore) - Number(a.overlapScore) ||
        String(a.id).localeCompare(String(b.id)),
    );
  }

  async blockedUsers(userId: string): Promise<Record<string, unknown>[]> {
    const rows = await this.blocks.findBy({ blockerId: userId });
    return Promise.all(
      rows.map(async (row) => {
        const profile = await this.profileRow(row.blockedId);
        return {
          id: row.blockedId,
          public: {
            displayName: profile.publicDisplayName,
            bio: profile.publicBio,
          },
        };
      }),
    );
  }

  private pair(a: string, b: string): { a: string; b: string } {
    return a < b ? { a, b } : { a: b, b: a };
  }
  private async profileRow(userId: string): Promise<ProfileEntity> {
    let row = await this.profiles.findOneBy({ userId });
    if (!row)
      row = await this.profiles.save(
        this.profiles.create({
          userId,
          publicDisplayName: "",
          publicBio: "",
          friendsNote: "",
          privateNote: "",
        }),
      );
    return row;
  }
  private async viewerState(
    viewerId: string,
    targetId: string,
  ): Promise<Viewer> {
    if (viewerId === targetId) return "owner";
    if (
      await this.blocks.exists({
        where: [
          { blockerId: viewerId, blockedId: targetId },
          { blockerId: targetId, blockedId: viewerId },
        ],
      })
    )
      return "blocked";
    const { a, b } = this.pair(viewerId, targetId);
    const friendship = await this.friendships.findOneBy({
      userAId: a,
      userBId: b,
      status: "accepted",
    });
    return friendship ? "friend" : "stranger";
  }
  private group(rows: PreferenceEntity[]): Record<string, string[]> {
    return {
      genres: rows.filter((r) => r.kind === "genre").map((r) => r.value),
      artists: rows.filter((r) => r.kind === "artist").map((r) => r.value),
      tracks: rows.filter((r) => r.kind === "track").map((r) => r.value),
    };
  }

  private async enqueueControlAccessChanged(
    manager: EntityManager,
    leftUserId: string,
    rightUserId: string,
    reason: "blocked" | "friendship_removed",
  ): Promise<void> {
    const grants = await manager
      .getRepository(DeviceControlGrantEntity)
      .createQueryBuilder("grant")
      .where(
        "((grant.owner_user_id = :leftUserId AND grant.grantee_user_id = :rightUserId) OR (grant.owner_user_id = :rightUserId AND grant.grantee_user_id = :leftUserId))",
        { leftUserId, rightUserId },
      )
      .andWhere("grant.revoked_at IS NULL")
      .getMany();
    const outbox = manager.getRepository(VoteOutboxEntity);
    for (const grant of grants) {
      await outbox.save(
        outbox.create({
          topic: "control.access_changed",
          aggregateId: grant.deviceId,
          payload: {
            grantId: grant.id,
            deviceId: grant.deviceId,
            ownerUserId: grant.ownerUserId,
            granteeUserId: grant.granteeUserId,
            reason,
          },
          publishedAt: null,
        }),
      );
    }
  }
}
