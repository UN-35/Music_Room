import { forwardRef, Inject, Injectable, Logger } from "@nestjs/common";
import {
  ConnectedSocket,
  MessageBody,
  type OnGatewayConnection,
  SubscribeMessage,
  WebSocketGateway,
  WebSocketServer,
} from "@nestjs/websockets";
import type { Server, Socket } from "socket.io";
import { InjectRepository } from "@nestjs/typeorm";
import { DataSource, Repository } from "typeorm";
import { AccessTokenService } from "../auth/services/access-token.service";
import { AuthSessionEntity } from "../auth/entities/auth-session.entity";
import { UserEntity } from "../auth/entities/user.entity";
import { ACCESS_TOKEN_TYPE, AccountStatus } from "../auth/auth.constants";
import { BlockEntity } from "../social/entities/block.entity";
import {
  PlaylistEntity,
  PlaylistInvitationEntity,
} from "../playlists/entities/playlist.entity";
import { VoteEventsService } from "./vote-events.service";
import { VoteOutboxEntity } from "./entities/vote-event.entity";
import { DeviceControlGrantEntity } from "../control/entities/control.entity";
import {
  PlaybackDeviceEntity,
  ProviderConnectionEntity,
} from "../providers/entities/provider.entity";
import { FriendshipEntity } from "../social/entities/friendship.entity";
import { RateLimitService } from "../auth/services/rate-limit.service";
type AuthSocket = Socket & { userId?: string; sessionId?: string };
@Injectable()
@WebSocketGateway({
  namespace: "/events",
})
export class VoteEventsGateway implements OnGatewayConnection {
  @WebSocketServer() server!: Server;
  private readonly logger = new Logger(VoteEventsGateway.name);
  constructor(
    private readonly dataSource: DataSource,
    private readonly tokens: AccessTokenService,
    @InjectRepository(AuthSessionEntity)
    private readonly sessions: Repository<AuthSessionEntity>,
    @InjectRepository(UserEntity)
    private readonly users: Repository<UserEntity>,
    @InjectRepository(PlaylistEntity)
    private readonly playlists: Repository<PlaylistEntity>,
    @InjectRepository(PlaylistInvitationEntity)
    private readonly playlistInvitations: Repository<PlaylistInvitationEntity>,
    @InjectRepository(BlockEntity)
    private readonly blocks: Repository<BlockEntity>,
    @Inject(forwardRef(() => VoteEventsService))
    private readonly events: VoteEventsService,
    private readonly rateLimits: RateLimitService,
  ) {}

  afterInit(server: Server): void {
    server.use((socket, next) => {
      void this.authenticate(socket as AuthSocket)
        .then(() => next())
        .catch((error: Error) => next(error));
    });
  }

  /**
   * Personal rooms let user- and session-scoped events reach exactly their audience
   * instead of scanning every connected socket.
   */
  async handleConnection(socket: AuthSocket): Promise<void> {
    if (!socket.userId || !socket.sessionId) return;
    await socket.join([userRoom(socket.userId), sessionRoom(socket.sessionId)]);
  }

  private async authenticate(socket: AuthSocket): Promise<void> {
    await this.rateLimits.consumePolicy({
      policy: "socket",
      scope: "socket-auth",
      subject: socket.handshake.address || "unknown",
    });
    const auth = socket.handshake.auth as Record<string, unknown>;
    const candidate = auth["accessToken"];
    const raw =
      (typeof candidate === "string" ? candidate : undefined) ??
      socket.handshake.headers.authorization?.replace(/^Bearer /i, "");
    if (typeof raw !== "string") throw this.authError("AUTH_SESSION_INVALID");
    let claims: Awaited<ReturnType<AccessTokenService["verify"]>>;
    try {
      claims = await this.tokens.verify(raw);
    } catch (error) {
      if (error instanceof Error && error.name === "TokenExpiredError")
        throw this.authError("AUTH_ACCESS_EXPIRED");
      throw this.authError("AUTH_SESSION_INVALID");
    }
    if (claims.typ !== ACCESS_TOKEN_TYPE || claims.email_verified !== true)
      throw this.authError("AUTH_SESSION_INVALID");
    socket.userId = claims.sub;
    socket.sessionId = claims.sid;
    let session: AuthSessionEntity | null;
    let user: UserEntity | null;
    try {
      [session, user] = await Promise.all([
        this.sessions.findOneBy({ id: claims.sid, userId: claims.sub }),
        this.users.findOneBy({ id: claims.sub }),
      ]);
    } catch {
      // A database outage is not a session verdict: clients retry instead of
      // signing out.
      const unavailable = new Error("SERVICE_UNAVAILABLE") as Error & {
        data?: unknown;
      };
      unavailable.data = {
        code: "SERVICE_UNAVAILABLE",
        message: "Realtime is temporarily unavailable.",
      };
      throw unavailable;
    }
    if (
      !session ||
      session.revokedAt ||
      session.expiresAt <= new Date() ||
      !user ||
      user.status !== AccountStatus.Active ||
      !user.emailVerifiedAt
    )
      throw this.authError("AUTH_SESSION_INVALID");
  }

  private authError(
    code: "AUTH_ACCESS_EXPIRED" | "AUTH_SESSION_INVALID",
  ): Error & { data?: unknown } {
    const error = new Error(code) as Error & { data?: unknown };
    error.data = { code, message: "Authentication is required." };
    return error;
  }

  @SubscribeMessage("join_event")
  async join(
    @ConnectedSocket() socket: AuthSocket,
    @MessageBody() body: { eventId?: string },
  ): Promise<{ joined: boolean }> {
    if (
      !socket.userId ||
      !socket.sessionId ||
      !(await this.isSessionValid(socket.userId, socket.sessionId)) ||
      !body?.eventId ||
      !(await this.events.authorizeView(socket.userId, body.eventId))
    )
      return { joined: false };
    await socket.join(`vote-event:${body.eventId}`);
    return { joined: true };
  }

  @SubscribeMessage("join_playlist")
  async joinPlaylist(
    @ConnectedSocket() socket: AuthSocket,
    @MessageBody() body: { playlistId?: string },
  ): Promise<{ joined: boolean }> {
    if (
      !socket.userId ||
      !socket.sessionId ||
      !(await this.isSessionValid(socket.userId, socket.sessionId)) ||
      !body?.playlistId ||
      !(await this.authorizePlaylistView(socket.userId, body.playlistId))
    ) {
      return { joined: false };
    }
    await socket.join(`playlist:${body.playlistId}`);
    return { joined: true };
  }

  private async isSessionValid(
    userId: string,
    sessionId: string,
  ): Promise<boolean> {
    const [session, user] = await Promise.all([
      this.sessions.findOneBy({ id: sessionId, userId }),
      this.users.findOneBy({ id: userId }),
    ]);
    return Boolean(
      session &&
      !session.revokedAt &&
      session.expiresAt > new Date() &&
      user &&
      user.status === AccountStatus.Active &&
      user.emailVerifiedAt,
    );
  }
  async emitCommitted(row: VoteOutboxEntity): Promise<boolean> {
    if (!this.server) return false;
    if (row.topic === "auth.session_revoked") {
      const sockets = await this.server
        .in(sessionRoom(row.aggregateId))
        .fetchSockets();
      let disconnected = 0;
      for (const socket of sockets) {
        const candidate = socket as unknown as AuthSocket;
        if (candidate.sessionId !== row.aggregateId) continue;
        candidate.emit("auth.session_revoked", {
          code: "AUTH_SESSION_REVOKED",
          eventId: row.id,
        });
        candidate.disconnect(true);
        disconnected += 1;
      }
      this.logger.log(
        `Session revocation event=${row.id} disconnected ${disconnected} socket(s)`,
      );
      return true;
    }
    if (row.topic.startsWith("control.")) {
      // Only the device owner and users holding a grant on the device can ever be
      // authorized, so only their sockets are considered and revalidated.
      const audience = await this.controlAudience(row);
      if (audience.length === 0) return true;
      const sockets = await this.server
        .in(audience.map(userRoom))
        .fetchSockets();
      await this.deliver(
        sockets as unknown as AuthSocket[],
        row,
        (userId) => this.authorizeControlEvent(userId, row),
        false,
      );
      return true;
    }
    const sockets = await this.server.in(this.roomFor(row)).fetchSockets();
    await this.deliver(
      sockets as unknown as AuthSocket[],
      row,
      (userId) => this.isCurrentViewer(userId, row),
      true,
    );
    return true;
  }

  /**
   * Revalidates every recipient before delivery: invalid sessions are disconnected,
   * and authorization is evaluated once per user for this event. Sessions are checked
   * in one query rather than one per socket.
   */
  private async deliver(
    sockets: AuthSocket[],
    row: VoteOutboxEntity,
    authorize: (userId: string) => Promise<boolean>,
    disconnectUnauthorized: boolean,
  ): Promise<void> {
    const valid = await this.validSessions(sockets);
    const decisions = new Map<string, Promise<boolean>>();
    for (const candidate of sockets) {
      const { userId, sessionId } = candidate;
      if (!userId || !sessionId || !valid.has(sessionId)) {
        candidate.disconnect(true);
        continue;
      }
      let decision = decisions.get(userId);
      if (!decision) {
        decision = authorize(userId);
        decisions.set(userId, decision);
      }
      if (await decision) {
        candidate.emit(row.topic, { ...row.payload, eventId: row.id });
      } else if (disconnectUnauthorized) {
        candidate.disconnect(true);
      }
    }
  }

  private async validSessions(sockets: AuthSocket[]): Promise<Set<string>> {
    const sessionIds = [
      ...new Set(
        sockets
          .map((socket) => socket.sessionId)
          .filter((id): id is string => typeof id === "string"),
      ),
    ];
    if (sessionIds.length === 0) return new Set();
    const rows = await this.sessions
      .createQueryBuilder("session")
      .innerJoin(UserEntity, "user", "user.id = session.user_id")
      .select("session.id", "id")
      .addSelect("session.user_id", "userId")
      .where("session.id IN (:...sessionIds)", { sessionIds })
      .andWhere("session.revoked_at IS NULL")
      .andWhere("session.expires_at > now()")
      .andWhere("user.status = :active", { active: AccountStatus.Active })
      .andWhere("user.email_verified_at IS NOT NULL")
      .getRawMany<{ id: string; userId: string }>();
    const owners = new Map(
      sockets.map((socket) => [socket.sessionId, socket.userId]),
    );
    return new Set(
      rows.filter((row) => owners.get(row.id) === row.userId).map((r) => r.id),
    );
  }

  private async controlAudience(row: VoteOutboxEntity): Promise<string[]> {
    if (
      row.topic === "control.grant_created" ||
      row.topic === "control.grant_updated" ||
      row.topic === "control.grant_revoked" ||
      row.topic === "control.access_changed"
    ) {
      return [row.payload.ownerUserId, row.payload.granteeUserId].filter(
        (id): id is string => typeof id === "string",
      );
    }
    const device = await this.dataSource
      .getRepository(PlaybackDeviceEntity)
      .findOneBy({ id: row.aggregateId });
    if (!device) return [];
    const connection = await this.dataSource
      .getRepository(ProviderConnectionEntity)
      .findOneBy({ id: device.connectionId });
    if (!connection) return [];
    const grants = await this.dataSource
      .getRepository(DeviceControlGrantEntity)
      .find({
        where: { deviceId: device.id },
        select: { granteeUserId: true },
      });
    return [
      ...new Set([
        connection.userId,
        ...grants.map((grant) => grant.granteeUserId),
      ]),
    ];
  }

  private roomFor(row: VoteOutboxEntity): string {
    return row.topic.startsWith("playlist.")
      ? `playlist:${row.aggregateId}`
      : `vote-event:${row.aggregateId}`;
  }

  private async isCurrentViewer(
    userId: string,
    row: VoteOutboxEntity,
  ): Promise<boolean> {
    if (row.topic === "playlist.deleted") {
      return this.authorizeDeletedPlaylistView(userId, row);
    }
    if (row.topic.startsWith("playlist.")) {
      return this.authorizePlaylistView(userId, row.aggregateId);
    }
    return this.events.authorizeView(userId, row.aggregateId);
  }

  private async authorizeDeletedPlaylistView(
    userId: string,
    row: VoteOutboxEntity,
  ): Promise<boolean> {
    const ownerUserId = row.payload.ownerUserId;
    if (typeof ownerUserId !== "string") return false;
    if (ownerUserId === userId) return true;
    const blocked = await this.blocks.exists({
      where: [
        { blockerId: ownerUserId, blockedId: userId },
        { blockerId: userId, blockedId: ownerUserId },
      ],
    });
    if (blocked) return false;
    if (row.payload.visibility === "public") return true;
    const audience = row.payload.authorizedUserIds;
    return Array.isArray(audience) && audience.includes(userId);
  }

  private async authorizePlaylistView(
    userId: string,
    playlistId: string,
  ): Promise<boolean> {
    const playlist = await this.playlists.findOneBy({ id: playlistId });
    if (!playlist) return false;
    if (playlist.ownerUserId === userId) return true;
    const blocked = await this.blocks.exists({
      where: [
        { blockerId: playlist.ownerUserId, blockedId: userId },
        { blockerId: userId, blockedId: playlist.ownerUserId },
      ],
    });
    if (blocked) return false;
    if (playlist.visibility === "public") return true;
    return this.playlistInvitations.existsBy({
      playlistId,
      invitedUserId: userId,
    });
  }

  private async authorizeControlEvent(
    userId: string,
    row: VoteOutboxEntity,
  ): Promise<boolean> {
    if (
      row.topic === "control.grant_created" ||
      row.topic === "control.grant_updated" ||
      row.topic === "control.grant_revoked" ||
      row.topic === "control.access_changed"
    ) {
      return (
        row.payload.ownerUserId === userId ||
        row.payload.granteeUserId === userId
      );
    }

    const device = await this.dataSource
      .getRepository(PlaybackDeviceEntity)
      .findOneBy({ id: row.aggregateId });
    if (!device) return false;
    const connection = await this.dataSource
      .getRepository(ProviderConnectionEntity)
      .findOneBy({ id: device.connectionId });
    if (!connection) return false;
    if (connection.userId === userId) return true;

    const grant = await this.dataSource
      .getRepository(DeviceControlGrantEntity)
      .createQueryBuilder("grant")
      .where("grant.grantee_user_id = :userId", { userId })
      .andWhere("grant.owner_user_id = :ownerUserId", {
        ownerUserId: connection.userId,
      })
      .andWhere("grant.provider_connection_id = :connectionId", {
        connectionId: connection.id,
      })
      .andWhere("grant.device_id = :deviceId", { deviceId: device.id })
      .andWhere("grant.provider_device_id = :providerDeviceId", {
        providerDeviceId: device.providerDeviceId,
      })
      .andWhere("grant.revoked_at IS NULL")
      .andWhere("(grant.expires_at IS NULL OR grant.expires_at > :now)", {
        now: new Date(),
      })
      .getOne();
    if (!grant) return false;

    const [a, b] = [connection.userId, userId].sort() as [string, string];
    const [friend, blocked] = await Promise.all([
      this.dataSource.getRepository(FriendshipEntity).existsBy({
        userAId: a,
        userBId: b,
        status: "accepted",
      }),
      this.blocks.exists({
        where: [
          { blockerId: connection.userId, blockedId: userId },
          { blockerId: userId, blockedId: connection.userId },
        ],
      }),
    ]);
    return friend && !blocked;
  }
}

function userRoom(userId: string): string {
  return `user:${userId}`;
}

function sessionRoom(sessionId: string): string {
  return `session:${sessionId}`;
}
