import { ConfigService } from "@nestjs/config";
import type { DataSource } from "typeorm";
import { AuthSessionEntity } from "../auth/entities/auth-session.entity";
import { UserEntity } from "../auth/entities/user.entity";
import { AccountStatus } from "../auth/auth.constants";
import type { RedisService } from "../infrastructure/redis/redis.service";
import type { AuditService } from "../audit/audit.service";
import type { ClientMetadata } from "../common/request/client-metadata";
import { ProviderConnectionEntity } from "./entities/provider.entity";
import { ProviderSecretsService } from "./provider-secrets.service";
import { SpotifyAccountsService } from "./spotify-accounts.service";
import type { ProviderContext } from "./provider.types";

const principal = {
  userId: "user",
  sessionId: "session",
  authenticatedAt: new Date(),
};
const client: ClientMetadata = {
  installationId: "test",
  platform: "web",
  device: "browser",
  appVersion: "test",
  requestId: "test",
  ipAddress: "127.0.0.1",
};
const scopes =
  "user-read-private user-read-playback-state user-modify-playback-state";

function setup(): {
  service: SpotifyAccountsService;
  config: ConfigService;
  secrets: ProviderSecretsService;
  redis: {
    putExpiring: jest.Mock<Promise<void>, [string, string, number]>;
    consume: jest.Mock<Promise<string | null>, [string]>;
  };
  states: Map<string, string>;
  session: { revokedAt: Date | null; expiresAt: Date };
  connection: {
    id: string;
    userId: string;
    provider: string;
    status: string;
    encryptedAccessToken: string;
    encryptedRefreshToken: string;
    tokenExpiresAt: Date;
  };
  manager: { query: jest.Mock<Promise<void>, [string, unknown[]]> };
  connectionRepository: { save: jest.Mock };
} {
  const config = new ConfigService({
    SPOTIFY_CLIENT_ID: "client",
    SPOTIFY_CLIENT_SECRET: "secret",
    SPOTIFY_REDIRECT_URI: "http://127.0.0.1:3000/v1/providers/spotify/callback",
    FIELD_ENCRYPTION_KEY: "test-encryption-key-with-at-least-32-characters",
  });
  const secrets = new ProviderSecretsService(config);
  const states = new Map<string, string>();
  const redis = {
    putExpiring: jest.fn((key: string, value: string, seconds: number) => {
      expect(seconds).toBeGreaterThan(0);
      states.set(key, value);
      return Promise.resolve();
    }),
    consume: jest.fn((key: string) => {
      const value = states.get(key);
      states.delete(key);
      return Promise.resolve(value ?? null);
    }),
  };
  const session = {
    revokedAt: null as Date | null,
    expiresAt: new Date(Date.now() + 60_000),
  };
  const connection = {
    id: "connection",
    userId: "user",
    provider: "spotify",
    status: "connected",
    encryptedAccessToken: secrets.encrypt("old-access"),
    encryptedRefreshToken: secrets.encrypt("old-refresh"),
    tokenExpiresAt: new Date(0),
  };
  const builder = {
    addSelect: jest.fn().mockReturnThis(),
    where: jest.fn().mockReturnThis(),
    setLock: jest.fn().mockReturnThis(),
    getOne: jest.fn(() => Promise.resolve(connection)),
  };
  const connectionRepository = {
    findOneByOrFail: jest.fn(() => Promise.resolve(connection)),
    createQueryBuilder: jest.fn(() => builder),
    save: jest.fn(() => Promise.resolve(connection)),
  };
  const update = jest.fn();
  const getRepository = jest.fn((entity: unknown) => {
    if (entity === AuthSessionEntity)
      return { findOneBy: jest.fn(() => Promise.resolve(session)) };
    if (entity === UserEntity)
      return {
        findOneBy: jest.fn(() =>
          Promise.resolve({ status: AccountStatus.Active }),
        ),
      };
    if (entity === ProviderConnectionEntity) return connectionRepository;
    return { update };
  });
  const manager = {
    getRepository,
    query: jest
      .fn<Promise<void>, [string, unknown[]]>()
      .mockResolvedValue(undefined),
  };
  const dataSource = {
    getRepository,
    transaction: <T>(action: (manager: unknown) => Promise<T>): Promise<T> =>
      action(manager),
  };
  const audit = { record: jest.fn() };
  const service = new SpotifyAccountsService(
    config,
    dataSource as unknown as DataSource,
    secrets,
    redis as unknown as RedisService,
    audit as unknown as AuditService,
  );
  return {
    service,
    config,
    secrets,
    redis,
    states,
    session,
    connection,
    manager,
    connectionRepository,
  };
}

describe("Spotify account authorization", () => {
  it.each([
    ["/me/player/play?device_id=speaker", "PUT"],
    ["/me/player/pause?device_id=speaker", "PUT"],
    ["/me/player/next?device_id=speaker", "POST"],
    ["/me/player/queue?uri=spotify%3Atrack%3Atrack&device_id=speaker", "POST"],
    ["/me/player", "PUT"],
  ])(
    "accepts successful opaque playback acknowledgements for %s",
    async (path, method) => {
      const { service, connection } = setup();
      connection.tokenExpiresAt = new Date(Date.now() + 120000);
      jest
        .spyOn(globalThis, "fetch")
        .mockResolvedValue(
          new Response("opaque-command-acknowledgement", { status: 200 }),
        );
      const context: ProviderContext = {
        connectionId: "connection",
        userId: "user",
        provider: "spotify",
        providerSubject: null,
        scopes: [],
        loadCredentials: () => Promise.resolve(null),
      };
      await expect(service.request(context, path, method)).resolves.toBeNull();
    },
  );

  it("does not accept opaque text as a playback-state JSON response", async () => {
    const { service, connection } = setup();
    connection.tokenExpiresAt = new Date(Date.now() + 120000);
    jest
      .spyOn(globalThis, "fetch")
      .mockResolvedValue(new Response("not-json", { status: 200 }));
    const context: ProviderContext = {
      connectionId: "connection",
      userId: "user",
      provider: "spotify",
      providerSubject: null,
      scopes: [],
      loadCredentials: () => Promise.resolve(null),
    };
    await expect(service.request(context, "/me/player")).rejects.toMatchObject({
      code: "unavailable",
    });
  });

  it.each([200, 202, 204])(
    "accepts an empty successful playback response (%s)",
    async (status) => {
      const { service, connection } = setup();
      connection.tokenExpiresAt = new Date(Date.now() + 3600000);
      jest
        .spyOn(globalThis, "fetch")
        .mockResolvedValue(new Response(null, { status }));
      const context: ProviderContext = {
        connectionId: "connection",
        userId: "user",
        provider: "spotify",
        providerSubject: null,
        scopes: [],
        loadCredentials: () => Promise.resolve(null),
      };
      await expect(
        service.request(context, "/me/player/play?device_id=speaker", "PUT", {
          uris: ["spotify:track:track"],
        }),
      ).resolves.toBeNull();
    },
  );
  afterEach(() => jest.restoreAllMocks());

  it("uses a single-use expiring state and a confidential backend callback", async () => {
    const { service, states, redis } = setup();
    const { authorizationUrl } = await service.authorize(principal, client);
    const url = new URL(authorizationUrl);
    const pending = JSON.parse([...states.values()][0]!) as {
      userId: string;
      sessionId: string;
      verifier?: string;
    };
    expect(url.origin).toBe("https://accounts.spotify.com");
    expect(url.searchParams.get("redirect_uri")).toBe(
      "http://127.0.0.1:3000/v1/providers/spotify/callback",
    );
    expect(url.searchParams.has("code_challenge")).toBe(false);
    expect(url.searchParams.has("code_challenge_method")).toBe(false);
    expect(url.searchParams.has("client_secret")).toBe(false);
    expect(pending).toMatchObject({ userId: "user", sessionId: "session" });
    expect(pending.verifier).toBeUndefined();
    expect(redis.putExpiring.mock.calls[0]).toHaveLength(3);
    expect(redis.putExpiring.mock.calls[0]![2]).toBe(600);
  });

  it("stores encrypted user credentials after approval and rejects callback replay", async () => {
    const { service, secrets, manager } = setup();
    const fetchMock = jest
      .spyOn(globalThis, "fetch")
      .mockResolvedValueOnce(
        Response.json({
          access_token: "new-access",
          refresh_token: "new-refresh",
          expires_in: 3600,
          scope: scopes,
        }),
      )
      .mockResolvedValueOnce(Response.json({ id: "spotify-user" }));
    const state = new URL(
      (await service.authorize(principal, client)).authorizationUrl,
    ).searchParams.get("state")!;
    await service.callback(state, "authorization-code", false, client);
    const [tokenUrl, tokenRequest] = fetchMock.mock.calls[0]!;
    const tokenBody = new URLSearchParams(tokenRequest?.body as string);
    expect(tokenUrl).toBe("https://accounts.spotify.com/api/token");
    expect(tokenRequest?.headers).toMatchObject({
      Authorization: `Basic ${Buffer.from("client:secret").toString("base64")}`,
      "Content-Type": "application/x-www-form-urlencoded",
    });
    expect(tokenBody.get("grant_type")).toBe("authorization_code");
    expect(tokenBody.get("code")).toBe("authorization-code");
    expect(tokenBody.has("code_verifier")).toBe(false);
    const values = manager.query.mock.calls[0]![1];
    expect(values[0]).toBe("user");
    expect(values[1]).toBe("spotify-user");
    expect(secrets.decrypt(values[3] as string)).toBe("new-access");
    expect(secrets.decrypt(values[4] as string)).toBe("new-refresh");
    await expect(
      service.callback(state, "authorization-code", false, client),
    ).rejects.toThrow("expired");
    expect(fetchMock).toHaveBeenCalledTimes(2);
  });

  it("rejects cancelled, expired, and logged-out authorization without exchanging a code", async () => {
    const { service, session } = setup();
    const fetchMock = jest.spyOn(globalThis, "fetch");
    const state = new URL(
      (await service.authorize(principal, client)).authorizationUrl,
    ).searchParams.get("state")!;
    await expect(
      service.callback(state, undefined, true, client),
    ).rejects.toThrow("cancelled");
    await expect(
      service.callback(state, "code", false, client),
    ).rejects.toThrow("expired");
    const another = new URL(
      (await service.authorize(principal, client)).authorizationUrl,
    ).searchParams.get("state")!;
    session.revokedAt = new Date();
    await expect(
      service.callback(another, "code", false, client),
    ).rejects.toThrow("expired");
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it("refreshes expired tokens, preserves a refresh token when Spotify does not rotate it, and never returns it to the client", async () => {
    const { service, secrets, connection, connectionRepository } = setup();
    const fetchMock = jest
      .spyOn(globalThis, "fetch")
      .mockResolvedValueOnce(
        Response.json({ access_token: "fresh-access", expires_in: 3600 }),
      )
      .mockResolvedValueOnce(Response.json({ devices: [] }));
    const context: ProviderContext = {
      connectionId: "connection",
      userId: "user",
      provider: "spotify",
      providerSubject: null,
      scopes: [],
      loadCredentials: () => Promise.resolve(null),
    };
    await expect(
      service.request(context, "/me/player/devices"),
    ).resolves.toEqual({ devices: [] });
    expect(connectionRepository.save).toHaveBeenCalled();
    expect(secrets.decrypt(connection.encryptedAccessToken)).toBe(
      "fresh-access",
    );
    expect(secrets.decrypt(connection.encryptedRefreshToken)).toBe(
      "old-refresh",
    );
    expect(fetchMock.mock.calls[1]![1]?.headers).toMatchObject({
      Authorization: "Bearer fresh-access",
    });
    expect(connection.tokenExpiresAt.getTime()).toBeGreaterThan(Date.now());
  });

  it("maps Spotify rate limits to a stable error with retry information", async () => {
    const { service, connection } = setup();
    connection.tokenExpiresAt = new Date(Date.now() + 3600_000);
    jest
      .spyOn(globalThis, "fetch")
      .mockResolvedValue(
        new Response(null, { status: 429, headers: { "Retry-After": "12" } }),
      );
    const context: ProviderContext = {
      connectionId: "connection",
      userId: "user",
      provider: "spotify",
      providerSubject: null,
      scopes: [],
      loadCredentials: () => Promise.resolve(null),
    };
    await expect(
      service.request(context, "/me/player/devices"),
    ).rejects.toMatchObject({ code: "rate_limited", retryAfterSeconds: 12 });
  });

  it("disables authorization until server credentials are supplied", async () => {
    const { service, config } = setup();
    config.set("SPOTIFY_CLIENT_SECRET", "");
    expect(service.configured).toBe(false);
    await expect(service.authorize(principal, client)).rejects.toThrow(
      "not configured",
    );
  });
});
