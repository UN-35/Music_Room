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
import { Repository } from "typeorm";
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
    @InjectRepository(AuthSessionEntity)
    private readonly sessions: Repository<AuthSessionEntity>,
    @InjectRepository(UserEntity)
    private readonly users: Repository<UserEntity>,
    @Inject(forwardRef(() => VoteEventsService))
    private readonly events: VoteEventsService,
  ) {}

  afterInit(server: Server): void {
    server.use((socket, next) => {
      void this.authenticate(socket as AuthSocket)
        .then(() => next())
        .catch((error: Error) => next(error));
    });
  }

  private async authenticate(socket: AuthSocket): Promise<void> {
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
    const sockets = await this.server
      .in(`vote-event:${row.aggregateId}`)
      .fetchSockets();
    for (const socket of sockets) {
      const candidate = socket as unknown as AuthSocket;
      if (
        !candidate.userId ||
        !candidate.sessionId ||
        !(await this.isCurrentViewer(
          candidate.userId,
          candidate.sessionId,
          row.aggregateId,
        ))
      ) {
        candidate.disconnect(true);
        continue;
      }
      candidate.emit(row.topic, row.payload);
    }
    return true;
  }

  private async isCurrentViewer(
    userId: string,
    sessionId: string,
    eventId: string,
  ): Promise<boolean> {
    return Boolean(
      (await this.isSessionValid(userId, sessionId)) &&
      (await this.events.authorizeView(userId, eventId)),
    );
  }
}
