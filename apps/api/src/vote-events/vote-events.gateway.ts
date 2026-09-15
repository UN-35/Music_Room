import {
  forwardRef,
  Inject,
  Injectable,
  UnauthorizedException,
} from "@nestjs/common";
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
import { VoteEventsService } from "./vote-events.service";
import { VoteOutboxEntity } from "./entities/vote-event.entity";
type AuthSocket = Socket & { userId?: string; sessionId?: string };
@Injectable()
@WebSocketGateway({ namespace: "/events", cors: { origin: false } })
export class VoteEventsGateway {
  @WebSocketServer() server!: Server;
  constructor(
    private readonly tokens: AccessTokenService,
    private readonly dataSource: DataSource,
    @InjectRepository(AuthSessionEntity)
    private readonly sessions: Repository<AuthSessionEntity>,
    @InjectRepository(UserEntity)
    private readonly users: Repository<UserEntity>,
    @Inject(forwardRef(() => VoteEventsService))
    private readonly events: VoteEventsService,
  ) {}
  async handleConnection(socket: AuthSocket): Promise<void> {
    const auth = socket.handshake.auth as Record<string, unknown>;
    const candidate = auth["accessToken"];
    const raw =
      (typeof candidate === "string" ? candidate : undefined) ??
      socket.handshake.headers.authorization?.replace(/^Bearer /i, "");
    if (typeof raw !== "string") {
      socket.disconnect(true);
      return;
    }
    try {
      const claims = await this.tokens.verify(raw);
      const [session, user] = await Promise.all([
        this.sessions.findOneBy({ id: claims.sid, userId: claims.sub }),
        this.users.findOneBy({ id: claims.sub }),
      ]);
      if (
        claims.typ !== ACCESS_TOKEN_TYPE ||
        claims.email_verified !== true ||
        !session ||
        session.revokedAt ||
        session.expiresAt <= new Date() ||
        !user ||
        user.status !== AccountStatus.Active ||
        !user.emailVerifiedAt
      )
        throw new UnauthorizedException();
      socket.userId = claims.sub;
      socket.sessionId = claims.sid;
    } catch {
      socket.disconnect(true);
    }
  }
  @SubscribeMessage("join_event")
  async join(
    @ConnectedSocket() socket: AuthSocket,
    @MessageBody() body: { eventId?: string },
  ): Promise<{ joined: boolean }> {
    if (
      !socket.userId ||
      !body?.eventId ||
      !(await this.events.authorizeView(socket.userId, body.eventId))
    )
      return { joined: false };
    await socket.join(`vote-event:${body.eventId}`);
    return { joined: true };
  }
  emit(eventId: string, topic: string, payload: Record<string, unknown>): void {
    this.server?.to(`vote-event:${eventId}`).emit(topic, payload);
  }

  async dispatchPending(): Promise<void> {
    if (!this.server) return;
    while (true) {
      const dispatched = await this.dataSource.transaction(async (manager) => {
        const row = await manager
          .getRepository(VoteOutboxEntity)
          .createQueryBuilder("o")
          .where("o.published_at IS NULL")
          .orderBy("o.created_at", "ASC")
          .setLock("pessimistic_write")
          .setOnLocked("skip_locked")
          .getOne();
        if (!row) return false;
        this.server
          .to(`vote-event:${row.aggregateId}`)
          .emit(row.topic, row.payload);
        await manager
          .getRepository(VoteOutboxEntity)
          .update({ id: row.id }, { publishedAt: new Date() });
        return true;
      });
      if (!dispatched) return;
    }
  }
}
