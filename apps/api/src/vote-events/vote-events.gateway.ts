import { forwardRef, Inject, Injectable } from "@nestjs/common";
import {
  ConnectedSocket,
  MessageBody,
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
export class VoteEventsGateway {
  @WebSocketServer() server!: Server;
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
    try {
      const claims = await this.tokens.verify(raw);
      if (claims.typ !== ACCESS_TOKEN_TYPE || claims.email_verified !== true)
        throw this.authError("AUTH_SESSION_INVALID");
      socket.userId = claims.sub;
      socket.sessionId = claims.sid;
      const [session, user] = await Promise.all([
        this.sessions.findOneBy({ id: claims.sid, userId: claims.sub }),
        this.users.findOneBy({ id: claims.sub }),
      ]);
      if (
        !session ||
        session.revokedAt ||
        session.expiresAt <= new Date() ||
        !user ||
        user.status !== AccountStatus.Active ||
        !user.emailVerifiedAt
      )
        throw this.authError("AUTH_SESSION_INVALID");
    } catch (error) {
      if (this.isAuthError(error)) throw error;
      if (error instanceof Error && error.name === "TokenExpiredError")
        throw this.authError("AUTH_ACCESS_EXPIRED");
      throw this.authError("AUTH_SESSION_INVALID");
    }
  }

  private authError(
    code: "AUTH_ACCESS_EXPIRED" | "AUTH_SESSION_INVALID",
  ): Error & { data?: unknown } {
    const error = new Error(code) as Error & { data?: unknown };
    error.data = { code, message: "Authentication is required." };
    return error;
  }

  private isAuthError(error: unknown): boolean {
    return (
      error instanceof Error &&
      (error.message === "AUTH_ACCESS_EXPIRED" ||
        error.message === "AUTH_SESSION_INVALID")
    );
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
      const sockets = await this.server.fetchSockets();
      for (const socket of sockets) {
        const candidate = socket as unknown as AuthSocket;
        if (candidate.sessionId !== row.aggregateId) continue;
        candidate.emit("auth.session_revoked", {
          code: "AUTH_SESSION_REVOKED",
          eventId: row.id,
        });
        candidate.disconnect(true);
      }
      return true;
    }
    if (row.topic.startsWith("control.")) {
      const sockets = await this.server.fetchSockets();
      for (const socket of sockets) {
        const candidate = socket as unknown as AuthSocket;
        if (
          !candidate.userId ||
          !candidate.sessionId ||
          !(await this.isSessionValid(candidate.userId, candidate.sessionId))
        ) {
          candidate.disconnect(true);
          continue;
        }
        if (await this.authorizeControlEvent(candidate.userId, row)) {
          candidate.emit(row.topic, { ...row.payload, eventId: row.id });
        }
      }
      return true;
    }
    const room = this.roomFor(row);
    const sockets = await this.server.in(room).fetchSockets();
    for (const socket of sockets) {
      const candidate = socket as unknown as AuthSocket;
      if (
        !candidate.userId ||
        !candidate.sessionId ||
        !(await this.isCurrentViewer(
          candidate.userId,
          candidate.sessionId,
          row,
        ))
      ) {
        candidate.disconnect(true);
        continue;
      }
      candidate.emit(row.topic, { ...row.payload, eventId: row.id });
    }
    return true;
  }

  private roomFor(row: VoteOutboxEntity): string {
    return row.topic.startsWith("playlist.")
      ? `playlist:${row.aggregateId}`
      : `vote-event:${row.aggregateId}`;
  }

  private async isCurrentViewer(
    userId: string,
    sessionId: string,
    row: VoteOutboxEntity,
  ): Promise<boolean> {
    if (row.topic.startsWith("playlist.")) {
      if (row.topic === "playlist.deleted") {
        return (
          (await this.isSessionValid(userId, sessionId)) &&
          (await this.authorizeDeletedPlaylistView(userId, row))
        );
      }
      return Boolean(
        (await this.isSessionValid(userId, sessionId)) &&
        (await this.authorizePlaylistView(userId, row.aggregateId)),
      );
    }
    return Boolean(
      (await this.isSessionValid(userId, sessionId)) &&
      (await this.events.authorizeView(userId, row.aggregateId)),
    );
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
