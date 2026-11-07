import { createHash, randomBytes } from "node:crypto";
import {
  BadRequestException,
  Injectable,
  ServiceUnavailableException,
} from "@nestjs/common";
import { ConfigService } from "@nestjs/config";
import { DataSource } from "typeorm";
import { AuthSessionEntity } from "../auth/entities/auth-session.entity";
import { UserEntity } from "../auth/entities/user.entity";
import { AccountStatus } from "../auth/auth.constants";
import type { AuthPrincipal } from "../auth/guards/auth-principal";
import { RedisService } from "../infrastructure/redis/redis.service";
import { AuditService } from "../audit/audit.service";
import { AUDIT_ACTIONS } from "../audit/audit-actions";
import type { ClientMetadata } from "../common/request/client-metadata";
import {
  ProviderConnectionEntity,
  PlaybackDeviceEntity,
} from "./entities/provider.entity";
import { ProviderSecretsService } from "./provider-secrets.service";
import { ProviderError, type ProviderContext } from "./provider.types";

interface SpotifyTokens {
  access_token: string;
  refresh_token?: string;
  expires_in: number;
  scope?: string;
}

const SCOPES = [
  "user-read-private",
  "user-read-playback-state",
  "user-modify-playback-state",
];

@Injectable()
export class SpotifyAccountsService {
  constructor(
    private readonly config: ConfigService,
    private readonly dataSource: DataSource,
    private readonly secrets: ProviderSecretsService,
    private readonly redis: RedisService,
    private readonly audit: AuditService,
  ) {}

  get configured(): boolean {
    return Boolean(
      this.config.get<string>("SPOTIFY_CLIENT_ID") &&
      this.config.get<string>("SPOTIFY_CLIENT_SECRET"),
    );
  }

  async authorize(
    principal: AuthPrincipal,
    client: ClientMetadata,
  ): Promise<{ authorizationUrl: string }> {
    this.assertConfigured();
    const state = randomBytes(32).toString("base64url");
    await this.redis.putExpiring(
      this.stateKey(state),
      JSON.stringify(principal),
      600,
    );
    const query = new URLSearchParams({
      client_id: this.config.getOrThrow<string>("SPOTIFY_CLIENT_ID"),
      response_type: "code",
      redirect_uri: this.config.getOrThrow<string>("SPOTIFY_REDIRECT_URI"),
      scope: SCOPES.join(" "),
      state,
    });
    await this.audit.record({
      actorUserId: principal.userId,
      action: AUDIT_ACTIONS.ProviderConnect,
      outcome: "accepted",
      client,
      metadata: { provider: "spotify", stage: "authorization_started" },
    });
    return {
      authorizationUrl: `https://accounts.spotify.com/authorize?${query}`,
    };
  }

  async callback(
    state: string,
    code: string | undefined,
    denied: boolean,
    client: ClientMetadata,
  ): Promise<void> {
    if (!/^[A-Za-z0-9_-]{43}$/.test(state)) throw this.invalidState();
    const stored = await this.redis.consume(this.stateKey(state));
    if (!stored) throw this.invalidState();
    if (denied || !code)
      throw new BadRequestException({
        code: "SPOTIFY_AUTH_CANCELLED",
        message:
          "Spotify connection cancelled. Return to Music Room to try again.",
      });
    const pending = JSON.parse(stored) as {
      userId: string;
      sessionId: string;
    };
    const session = await this.dataSource
      .getRepository(AuthSessionEntity)
      .findOneBy({ id: pending.sessionId, userId: pending.userId });
    const user = await this.dataSource
      .getRepository(UserEntity)
      .findOneBy({ id: pending.userId });
    if (
      !session ||
      session.revokedAt ||
      session.expiresAt <= new Date() ||
      user?.status !== AccountStatus.Active
    )
      throw this.invalidState();
    const tokens = await this.exchange(
      new URLSearchParams({
        grant_type: "authorization_code",
        code,
        redirect_uri: this.config.getOrThrow<string>("SPOTIFY_REDIRECT_URI"),
      }),
    );
    const profile = await this.http<{ id: string }>(
      "https://api.spotify.com/v1/me",
      { headers: { Authorization: `Bearer ${tokens.access_token}` } },
    );
    if (!profile?.id || !tokens.refresh_token)
      throw new ProviderError(
        "authentication_required",
        "Spotify did not return the required account credentials.",
      );
    const scopes = (tokens.scope ?? "").split(" ").filter(Boolean);
    if (!SCOPES.every((scope) => scopes.includes(scope)))
      throw new ProviderError(
        "authentication_required",
        "Approve the requested Spotify permissions to connect.",
      );
    await this.dataSource.transaction(async (manager) => {
      await manager.query(
        `INSERT INTO provider_connections
        (user_id, provider, status, provider_subject, scopes, encrypted_access_token, encrypted_refresh_token, token_expires_at)
        VALUES ($1, 'spotify', 'connected', $2, $3::jsonb, $4, $5, $6)
        ON CONFLICT (user_id, provider) DO UPDATE SET status = 'connected', provider_subject = EXCLUDED.provider_subject,
        scopes = EXCLUDED.scopes, encrypted_access_token = EXCLUDED.encrypted_access_token,
        encrypted_refresh_token = EXCLUDED.encrypted_refresh_token, token_expires_at = EXCLUDED.token_expires_at, updated_at = now()`,
        [
          pending.userId,
          profile.id,
          JSON.stringify(scopes),
          this.secrets.encrypt(tokens.access_token),
          this.secrets.encrypt(tokens.refresh_token!),
          new Date(Date.now() + tokens.expires_in * 1000),
        ],
      );
      const connection = await manager
        .getRepository(ProviderConnectionEntity)
        .findOneByOrFail({ userId: pending.userId, provider: "spotify" });
      await manager
        .getRepository(PlaybackDeviceEntity)
        .update({ connectionId: connection.id }, { isAvailable: false });
      await this.audit.record({
        actorUserId: pending.userId,
        action: AUDIT_ACTIONS.ProviderConnect,
        outcome: "success",
        client,
        manager,
        metadata: { provider: "spotify" },
      });
    });
  }

  async request<T>(
    context: ProviderContext,
    path: string,
    method = "GET",
    body?: unknown,
  ): Promise<T | null> {
    if (context.provider !== "spotify")
      throw new ProviderError("unsupported", "Expected a Spotify connection.");
    const token = await this.accessToken(context);
    const init: RequestInit = {
      method,
      headers: {
        Authorization: `Bearer ${token}`,
        "Content-Type": "application/json",
      },
    };
    if (body !== undefined) init.body = JSON.stringify(body);
    return this.http<T>(`https://api.spotify.com/v1${path}`, init);
  }

  private async accessToken(context: ProviderContext): Promise<string> {
    return this.dataSource.transaction(async (manager) => {
      const repository = manager.getRepository(ProviderConnectionEntity);
      const connection = await repository
        .createQueryBuilder("c")
        .addSelect(["c.encryptedAccessToken", "c.encryptedRefreshToken"])
        .where(
          "c.id = :id AND c.user_id = :userId AND c.provider = 'spotify'",
          { id: context.connectionId, userId: context.userId },
        )
        .setLock("pessimistic_write")
        .getOne();
      if (
        !connection ||
        connection.status !== "connected" ||
        !connection.encryptedRefreshToken
      )
        throw new ProviderError(
          "authentication_required",
          "Connect Spotify in Music and devices.",
        );
      if (
        connection.encryptedAccessToken &&
        connection.tokenExpiresAt &&
        connection.tokenExpiresAt.getTime() > Date.now() + 60_000
      )
        return this.secrets.decrypt(connection.encryptedAccessToken);
      const tokens = await this.exchange(
        new URLSearchParams({
          grant_type: "refresh_token",
          refresh_token: this.secrets.decrypt(connection.encryptedRefreshToken),
        }),
      );
      connection.encryptedAccessToken = this.secrets.encrypt(
        tokens.access_token,
      );
      if (tokens.refresh_token)
        connection.encryptedRefreshToken = this.secrets.encrypt(
          tokens.refresh_token,
        );
      connection.tokenExpiresAt = new Date(
        Date.now() + tokens.expires_in * 1000,
      );
      connection.updatedAt = new Date();
      await repository.save(connection);
      return tokens.access_token;
    });
  }

  private async exchange(body: URLSearchParams): Promise<SpotifyTokens> {
    this.assertConfigured();
    const basic = Buffer.from(
      `${this.config.getOrThrow<string>("SPOTIFY_CLIENT_ID")}:${this.config.getOrThrow<string>("SPOTIFY_CLIENT_SECRET")}`,
    ).toString("base64");
    const tokens = await this.http<SpotifyTokens>(
      "https://accounts.spotify.com/api/token",
      {
        method: "POST",
        headers: {
          Authorization: `Basic ${basic}`,
          "Content-Type": "application/x-www-form-urlencoded",
        },
        body: body.toString(),
      },
    );
    if (
      !tokens?.access_token ||
      !Number.isFinite(tokens.expires_in) ||
      tokens.expires_in <= 0
    )
      throw new ProviderError(
        "unavailable",
        "Spotify returned an invalid token response.",
      );
    return tokens;
  }

  private async http<T>(url: string, init: RequestInit): Promise<T | null> {
    try {
      const response = await fetch(url, {
        ...init,
        signal: AbortSignal.timeout(10_000),
      });
      if (response.status === 429)
        throw new ProviderError(
          "rate_limited",
          "Spotify is busy. Please try again later.",
          Number(response.headers.get("retry-after")) || 1,
        );
      if (response.status === 401)
        throw new ProviderError(
          "authentication_required",
          "Reconnect your Spotify account in Music and devices.",
        );
      if (response.status === 400 && url.endsWith("/api/token")) {
        const tokenError = await response
          .clone()
          .json()
          .then((body: { error?: unknown }) => body.error)
          .catch(() => undefined);
        if (tokenError === "invalid_client")
          throw new ProviderError(
            "unavailable",
            "Spotify rejected the configured client credentials. Check that the client ID and secret belong to the same Spotify app.",
          );
        if (tokenError === "invalid_grant")
          throw new ProviderError(
            "authentication_required",
            "Spotify rejected the authorization code. Start a new connection and verify the redirect URI matches exactly.",
          );
        throw new ProviderError(
          "authentication_required",
          "Spotify could not exchange the authorization code. Start a new connection and try again.",
        );
      }
      if (response.status === 403 && url.includes("/me/player/"))
        throw new ProviderError(
          "playback_forbidden",
          "Spotify denied playback. Spotify Web API playback requires Premium; also check that this Spotify account is authorized for the developer app.",
        );
      if (response.status === 403)
        throw new ProviderError(
          "unsupported",
          "Spotify denied this request. Check the account's access to the developer app and the permissions granted during connection.",
        );
      if (response.status === 404 && url.includes("/me/player"))
        throw new ProviderError(
          "device_unavailable",
          "Open Spotify on your playback device, then sync devices again.",
        );
      if (!response.ok)
        throw new ProviderError(
          "unavailable",
          "Spotify could not complete the request.",
        );
      const endpoint = new URL(url);
      const playbackWrite =
        endpoint.hostname === "api.spotify.com" &&
        /^\/v1\/me\/player(?:\/(?:play|pause|next|previous|queue|shuffle|repeat|volume|seek))?$/.test(
          endpoint.pathname,
        ) &&
        (init.method === "PUT" || init.method === "POST");
      // Some Spotify clients return 200 plus an opaque text acknowledgement.
      // A successful player write has no response data to decode. Reads and
      // OAuth token exchanges must continue to validate their JSON bodies.
      if (response.status === 204 || playbackWrite) {
        await response.body?.cancel().catch(() => undefined);
        return null;
      }
      const text = await response.text();
      return text.trim() ? (JSON.parse(text) as T) : null;
    } catch (error) {
      if (error instanceof ProviderError) throw error;
      throw new ProviderError(
        error instanceof Error &&
          (error.name === "TimeoutError" || error.name === "AbortError")
          ? "timeout"
          : "unavailable",
        "Spotify could not be reached. Please try again.",
      );
    }
  }

  private assertConfigured(): void {
    if (!this.configured)
      throw new ServiceUnavailableException({
        code: "SPOTIFY_NOT_CONFIGURED",
        message: "Spotify is not configured on the server yet.",
      });
  }
  private stateKey(state: string): string {
    return `spotify:oauth:${createHash("sha256").update(state).digest("hex")}`;
  }
  private invalidState(): BadRequestException {
    return new BadRequestException({
      code: "SPOTIFY_STATE_INVALID",
      message:
        "This Spotify connection request expired. Start again in Music Room.",
    });
  }
}
