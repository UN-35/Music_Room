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
import { AccessTokenService } from "../auth/services/access-token.service";
import { VoteEventsService } from "./vote-events.service";
type AuthSocket = Socket & { userId?: string };
@Injectable()
@WebSocketGateway({ namespace: "/events", cors: { origin: false } })
export class VoteEventsGateway {
  @WebSocketServer() server!: Server;
  constructor(
    private readonly tokens: AccessTokenService,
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
      if (claims.email_verified !== true) throw new UnauthorizedException();
      socket.userId = claims.sub;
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
}
