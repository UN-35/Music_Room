import { randomUUID } from "node:crypto";

import { UnauthorizedException, type INestApplication } from "@nestjs/common";
import { Test } from "@nestjs/testing";
import { DataSource } from "typeorm";
import request, {
  type Response as HttpResponse,
  type Test as HttpTest,
} from "supertest";

import { AppModule } from "../../src/app.module";
import type { AuthTokensDto, SessionDto } from "../../src/auth/dto/auth.dto";
import { GoogleAuthIntent } from "../../src/auth/dto/auth.dto";
import type {
  GoogleIdentityVerifier,
  VerifiedGoogleIdentity,
} from "../../src/auth/google/google-identity-verifier";
import { GOOGLE_IDENTITY_VERIFIER } from "../../src/auth/google/google-identity-verifier";
import { configureApplication } from "../../src/bootstrap";
import {
  EMAIL_SENDER,
  type EmailMessage,
  type EmailSender,
} from "../../src/notifications/email-sender";
import { DemoProvider } from "../../src/providers/demo.provider";
import { ProvidersService } from "../../src/providers/providers.service";
import type { ProviderTrack } from "../../src/providers/provider.types";

class CapturingEmailSender implements EmailSender {
  messages: EmailMessage[] = [];

  send(message: EmailMessage): Promise<void> {
    this.messages.push(message);
    return Promise.resolve();
  }
}

class FakeGoogleVerifier implements GoogleIdentityVerifier {
  identities = new Map<string, VerifiedGoogleIdentity>();

  verify(idToken: string): Promise<VerifiedGoogleIdentity> {
    const identity = this.identities.get(idToken);
    if (!identity) {
      return Promise.reject(new UnauthorizedException("Invalid Google token"));
    }
    return Promise.resolve(identity);
  }
}

const clientHeaders = {
  "x-installation-id": "integration-installation",
  "x-client-platform": "android",
  "x-client-device": "integration-device",
  "x-client-app-version": "0.1.0-test",
};

function fromClient(test: HttpTest): HttpTest {
  return test.set(clientHeaders);
}

function fromInstallation(test: HttpTest, installationId: string): HttpTest {
  return test.set({
    ...clientHeaders,
    "x-installation-id": installationId,
    "x-client-device": `device-${installationId}`,
  });
}

function responseBody<T>(response: HttpResponse): T {
  return JSON.parse(response.text) as T;
}

function extractOpaqueToken(message: EmailMessage): string {
  const match = message.text.match(
    /[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\.[A-Za-z0-9_-]{40,}/i,
  );
  if (!match) throw new Error("Expected an opaque token in captured email");
  return match[0];
}

describe("identity API with PostgreSQL", () => {
  let app: INestApplication;
  let server: Parameters<typeof request>[0];
  let dataSource: DataSource;
  let email: CapturingEmailSender;
  let google: FakeGoogleVerifier;

  beforeAll(async () => {
    email = new CapturingEmailSender();
    google = new FakeGoogleVerifier();
    const moduleRef = await Test.createTestingModule({ imports: [AppModule] })
      .overrideProvider(EMAIL_SENDER)
      .useValue(email)
      .overrideProvider(GOOGLE_IDENTITY_VERIFIER)
      .useValue(google)
      .compile();
    app = moduleRef.createNestApplication();
    configureApplication(app);
    await app.listen(0, "127.0.0.1");
    server = app.getHttpServer() as Parameters<typeof request>[0];
    dataSource = app.get(DataSource);
  });

  afterAll(async () => app.close());

  beforeEach(async () => {
    email.messages = [];
    google.identities.clear();
    await dataSource.query(
      "TRUNCATE TABLE users, audit_logs RESTART IDENTITY CASCADE",
    );
    await dataSource.query(
      "TRUNCATE TABLE canonical_artists, canonical_tracks RESTART IDENTITY CASCADE",
    );
  });

  async function registerVerifyLogin(
    userEmail = `${randomUUID()}@example.com`,
    password = "correct-horse-battery-staple",
  ): Promise<{ email: string; password: string; tokens: AuthTokensDto }> {
    const registration = await fromClient(
      request(server).post("/v1/auth/register"),
    )
      .send({ email: userEmail, password })
      .expect(202);
    const verificationToken = extractOpaqueToken(email.messages.at(-1)!);
    await fromClient(request(server).post("/v1/auth/email/verify"))
      .send({
        token: verificationToken,
        registrationProof: responseBody<{ registrationProof: string }>(
          registration,
        ).registrationProof,
      })
      .expect(200);
    const response = await fromClient(request(server).post("/v1/auth/login"))
      .send({ email: userEmail, password })
      .expect(200);
    return {
      email: userEmail,
      password,
      tokens: responseBody<AuthTokensDto>(response),
    };
  }

  async function loginExisting(
    account: { email: string; password: string },
    installationId: string,
  ): Promise<AuthTokensDto> {
    const response = await fromInstallation(
      request(server).post("/v1/auth/login"),
      installationId,
    )
      .send({ email: account.email, password: account.password })
      .expect(200);
    return responseBody<AuthTokensDto>(response);
  }

  it("enforces verification, single-use tokens, sessions, logout, and reset", async () => {
    const userEmail = `${randomUUID()}@example.com`;
    const oldPassword = "correct-horse-battery-staple";
    const registration = await fromClient(
      request(server).post("/v1/auth/register"),
    )
      .send({ email: userEmail, password: oldPassword })
      .expect(202);
    const verificationToken = extractOpaqueToken(email.messages[0]!);
    const registrationProof = responseBody<{ registrationProof: string }>(
      registration,
    ).registrationProof;

    await fromClient(request(server).post("/v1/auth/login"))
      .send({ email: userEmail, password: oldPassword })
      .expect(401);
    await fromClient(request(server).post("/v1/auth/email/verify"))
      .send({ token: verificationToken, registrationProof })
      .expect(200);
    await fromClient(request(server).post("/v1/auth/email/verify"))
      .send({ token: verificationToken })
      .expect(400);

    const login = await fromClient(request(server).post("/v1/auth/login"))
      .send({ email: userEmail, password: oldPassword })
      .expect(200);
    const tokens = responseBody<AuthTokensDto>(login);
    await request(server)
      .get("/v1/auth/me")
      .set("authorization", `Bearer ${tokens.accessToken}`)
      .expect(200)
      .expect((response) =>
        expect(responseBody<{ email: string }>(response).email).toBe(userEmail),
      );

    const unknownReset = await fromClient(
      request(server).post("/v1/auth/password/request-reset"),
    )
      .send({ email: `${randomUUID()}@example.com` })
      .expect(202);
    const knownReset = await fromClient(
      request(server).post("/v1/auth/password/request-reset"),
    )
      .send({ email: userEmail })
      .expect(202);
    expect(responseBody(knownReset)).toEqual(responseBody(unknownReset));
    const resetToken = extractOpaqueToken(email.messages.at(-1)!);
    const newPassword = "new-correct-horse-battery-staple";
    await fromClient(request(server).post("/v1/auth/password/reset"))
      .send({ token: resetToken, newPassword })
      .expect(200);
    await fromClient(request(server).post("/v1/auth/password/reset"))
      .send({ token: resetToken, newPassword })
      .expect(400);
    await request(server)
      .get("/v1/auth/me")
      .set("authorization", `Bearer ${tokens.accessToken}`)
      .expect(401);
    await fromClient(request(server).post("/v1/auth/refresh"))
      .send({ refreshToken: tokens.refreshToken })
      .expect(401);
    await fromClient(request(server).post("/v1/auth/login"))
      .send({ email: userEmail, password: oldPassword })
      .expect(401);
    const newLogin = await fromClient(request(server).post("/v1/auth/login"))
      .send({ email: userEmail, password: newPassword })
      .expect(200);
    const newTokens = responseBody<AuthTokensDto>(newLogin);
    await request(server)
      .post("/v1/auth/logout")
      .set(clientHeaders)
      .set("authorization", `Bearer ${newTokens.accessToken}`)
      .expect(204);
    await fromClient(request(server).post("/v1/auth/refresh"))
      .send({ refreshToken: newTokens.refreshToken })
      .expect(401);
  });

  it("replaces a pending password instead of activating an earlier attempt", async () => {
    const userEmail = `${randomUUID()}@example.com`;
    const attackerPassword = "attacker-password-value";
    const victimPassword = "victim-password-value";
    await fromClient(request(server).post("/v1/auth/register"))
      .send({ email: userEmail, password: attackerPassword })
      .expect(202);
    const attackerToken = extractOpaqueToken(email.messages.at(-1)!);
    const victimRegistration = await fromClient(
      request(server).post("/v1/auth/register"),
    )
      .send({ email: userEmail, password: victimPassword })
      .expect(202);
    const victimToken = extractOpaqueToken(email.messages.at(-1)!);
    const victimProof = responseBody<{ registrationProof: string }>(
      victimRegistration,
    ).registrationProof;
    expect(victimToken).not.toBe(attackerToken);
    await fromClient(request(server).post("/v1/auth/email/verify"))
      .send({ token: victimToken, registrationProof: victimProof })
      .expect(200);

    await fromClient(request(server).post("/v1/auth/login"))
      .send({ email: userEmail, password: attackerPassword })
      .expect(401);
    await fromClient(request(server).post("/v1/auth/login"))
      .send({ email: userEmail, password: victimPassword })
      .expect(200);
  });

  it("does not enumerate verified accounts in registration responses", async () => {
    const existing = await registerVerifyLogin();
    const unknownEmail = `${randomUUID()}@example.com`;
    const unknown = await fromClient(request(server).post("/v1/auth/register"))
      .send({ email: unknownEmail, password: "unknown-password-value" })
      .expect(202);
    const known = await fromClient(request(server).post("/v1/auth/register"))
      .send({ email: existing.email, password: "duplicate-password-value" })
      .expect(202);
    const unknownBody = responseBody<{
      message: string;
      registrationProof: string;
    }>(unknown);
    const knownBody = responseBody<{
      message: string;
      registrationProof: string;
    }>(known);
    expect(knownBody.message).toBe(unknownBody.message);
    expect(knownBody.registrationProof).toMatch(
      /^[0-9a-f-]{36}\.[A-Za-z0-9_-]{43}$/i,
    );
    expect(unknownBody.registrationProof).toMatch(
      /^[0-9a-f-]{36}\.[A-Za-z0-9_-]{43}$/i,
    );
    expect(knownBody.registrationProof.length).toBe(
      unknownBody.registrationProof.length,
    );
  });

  it("consumes sibling attempts after one attempt verifies", async () => {
    const userEmail = `${randomUUID()}@example.com`;
    const first = await fromClient(request(server).post("/v1/auth/register"))
      .send({ email: userEmail, password: "first-password-value" })
      .expect(202);
    const firstToken = extractOpaqueToken(email.messages.at(-1)!);
    const firstProof = responseBody<{ registrationProof: string }>(
      first,
    ).registrationProof;
    const second = await fromClient(request(server).post("/v1/auth/register"))
      .send({ email: userEmail, password: "second-password-value" })
      .expect(202);
    const secondToken = extractOpaqueToken(email.messages.at(-1)!);
    const secondProof = responseBody<{ registrationProof: string }>(
      second,
    ).registrationProof;

    await fromClient(request(server).post("/v1/auth/email/verify"))
      .send({ token: firstToken, registrationProof: firstProof })
      .expect(200);
    const rows = await dataSource.query<{ pending: string }[]>(
      "SELECT count(*) FILTER (WHERE consumed_at IS NULL)::text AS pending FROM registration_attempts WHERE email_normalized = $1",
      [userEmail],
    );
    expect(rows[0]?.pending).toBe("0");
    await fromClient(request(server).post("/v1/auth/email/resend-verification"))
      .send({ email: userEmail, registrationProof: secondProof })
      .expect(202);
    await fromClient(request(server).post("/v1/auth/email/verify"))
      .send({ token: secondToken, registrationProof: secondProof })
      .expect(400);
    await fromClient(request(server).post("/v1/auth/login"))
      .send({ email: userEmail, password: "first-password-value" })
      .expect(200);
    await fromClient(request(server).post("/v1/auth/login"))
      .send({ email: userEmail, password: "second-password-value" })
      .expect(401);
  });

  it("keeps independent attempts bound when the attacker registers second", async () => {
    const userEmail = `${randomUUID()}@example.com`;
    const victimPassword = "victim-password-value";
    const attackerPassword = "attacker-password-value";
    const victimRegistration = await fromClient(
      request(server).post("/v1/auth/register"),
    )
      .send({ email: userEmail, password: victimPassword })
      .expect(202);
    const victimToken = extractOpaqueToken(email.messages.at(-1)!);
    const victimProof = responseBody<{ registrationProof: string }>(
      victimRegistration,
    ).registrationProof;
    const attackerRegistration = await fromClient(
      request(server).post("/v1/auth/register"),
    )
      .send({ email: userEmail, password: attackerPassword })
      .expect(202);
    const attackerToken = extractOpaqueToken(email.messages.at(-1)!);
    const attackerProof = responseBody<{ registrationProof: string }>(
      attackerRegistration,
    ).registrationProof;

    await fromClient(request(server).post("/v1/auth/email/verify"))
      .send({ token: victimToken, registrationProof: victimProof })
      .expect(200);
    await fromClient(request(server).post("/v1/auth/login"))
      .send({ email: userEmail, password: victimPassword })
      .expect(200);
    await fromClient(request(server).post("/v1/auth/login"))
      .send({ email: userEmail, password: attackerPassword })
      .expect(401);

    await fromClient(request(server).post("/v1/auth/email/verify"))
      .send({ token: attackerToken, registrationProof: attackerProof })
      .expect(400);
  });

  it("rejects mixed attempt credentials and preserves verified accounts", async () => {
    const userEmail = `${randomUUID()}@example.com`;
    const first = await fromClient(request(server).post("/v1/auth/register"))
      .send({ email: userEmail, password: "first-password-value" })
      .expect(202);
    const firstToken = extractOpaqueToken(email.messages.at(-1)!);
    const firstProof = responseBody<{ registrationProof: string }>(
      first,
    ).registrationProof;
    const second = await fromClient(request(server).post("/v1/auth/register"))
      .send({ email: userEmail, password: "second-password-value" })
      .expect(202);
    const secondToken = extractOpaqueToken(email.messages.at(-1)!);
    const secondProof = responseBody<{ registrationProof: string }>(
      second,
    ).registrationProof;

    await fromClient(request(server).post("/v1/auth/email/verify"))
      .send({ token: firstToken, registrationProof: secondProof })
      .expect(400);
    await fromClient(request(server).post("/v1/auth/email/verify"))
      .send({ token: secondToken, registrationProof: secondProof })
      .expect(200);
    await fromClient(request(server).post("/v1/auth/register"))
      .send({ email: userEmail, password: "overwrite-password-value" })
      .expect(202);
    await fromClient(request(server).post("/v1/auth/login"))
      .send({ email: userEmail, password: "second-password-value" })
      .expect(200);
    await fromClient(request(server).post("/v1/auth/login"))
      .send({ email: userEmail, password: "overwrite-password-value" })
      .expect(401);
    await fromClient(request(server).post("/v1/auth/email/verify"))
      .send({ token: firstToken, registrationProof: firstProof })
      .expect(400);
  });

  it("revokes a session through its refresh credential", async () => {
    const account = await registerVerifyLogin();
    await fromClient(request(server).post("/v1/auth/logout/refresh"))
      .send({ refreshToken: account.tokens.refreshToken })
      .expect(204);
    await fromClient(request(server).post("/v1/auth/refresh"))
      .send({ refreshToken: account.tokens.refreshToken })
      .expect(401);
  });

  it("lists only privacy-safe owned sessions with deterministic current and status fields", async () => {
    const account = await registerVerifyLogin();
    const otherAccount = await registerVerifyLogin();
    const revokedTokens = await loginExisting(account, "revoked-installation");
    await loginExisting(account, "expired-installation");

    const initial = await request(server)
      .get("/v1/auth/sessions")
      .set("authorization", `Bearer ${account.tokens.accessToken}`)
      .expect(200);
    const initialSessions = responseBody<{ sessions: SessionDto[] }>(
      initial,
    ).sessions;
    const revoked = initialSessions.find(
      (session) => session.installationId === "revoked-installation",
    );
    const expired = initialSessions.find(
      (session) => session.installationId === "expired-installation",
    );
    if (!revoked || !expired) throw new Error("Expected session fixtures");

    await request(server)
      .delete(`/v1/auth/sessions/${revoked.id}`)
      .set(clientHeaders)
      .set("authorization", `Bearer ${account.tokens.accessToken}`)
      .expect(204);
    await dataSource.query(
      "UPDATE auth_sessions SET expires_at = now() - interval '1 minute' WHERE id = $1",
      [expired.id],
    );
    await dataSource.query(
      `UPDATE auth_sessions SET created_at = CASE
        WHEN installation_id = 'expired-installation' THEN now() - interval '1 minute'
        WHEN installation_id = 'revoked-installation' THEN now() - interval '2 minutes'
        ELSE now() - interval '3 minutes'
      END WHERE user_id = $1`,
      [account.tokens.user.id],
    );

    const listed = await request(server)
      .get("/v1/auth/sessions")
      .set("authorization", `Bearer ${account.tokens.accessToken}`)
      .expect(200);
    const body = responseBody<{ sessions: SessionDto[] }>(listed);
    expect(body.sessions.map(({ installationId }) => installationId)).toEqual([
      "expired-installation",
      "revoked-installation",
      clientHeaders["x-installation-id"],
    ]);
    expect(
      body.sessions.find(
        ({ installationId }) =>
          installationId === clientHeaders["x-installation-id"],
      ),
    ).toMatchObject({ current: true, status: "active" });
    expect(
      body.sessions.find(
        ({ installationId }) => installationId === "revoked-installation",
      ),
    ).toMatchObject({ current: false, status: "revoked" });
    expect(
      body.sessions.find(
        ({ installationId }) => installationId === "expired-installation",
      ),
    ).toMatchObject({ current: false, status: "expired" });
    expect(JSON.stringify(body)).not.toMatch(
      /accessToken|refreshToken|tokenHash|ipHash|authorization|provider/i,
    );

    const otherList = await request(server)
      .get("/v1/auth/sessions")
      .set("authorization", `Bearer ${otherAccount.tokens.accessToken}`)
      .expect(200);
    const otherSessions = responseBody<{ sessions: SessionDto[] }>(
      otherList,
    ).sessions;
    expect(otherSessions).toHaveLength(1);
    await request(server)
      .delete(`/v1/auth/sessions/${otherSessions[0]!.id}`)
      .set(clientHeaders)
      .set("authorization", `Bearer ${account.tokens.accessToken}`)
      .expect(409);
    await request(server)
      .get("/v1/auth/me")
      .set("authorization", `Bearer ${otherAccount.tokens.accessToken}`)
      .expect(200);
    await request(server)
      .get("/v1/auth/me")
      .set("authorization", `Bearer ${revokedTokens.accessToken}`)
      .expect(401);
  });

  it("revokes one owned session idempotently without revoking the current session", async () => {
    const account = await registerVerifyLogin();
    const remote = await loginExisting(account, "remote-installation");
    const sessions = responseBody<{ sessions: SessionDto[] }>(
      await request(server)
        .get("/v1/auth/sessions")
        .set("authorization", `Bearer ${account.tokens.accessToken}`)
        .expect(200),
    ).sessions;
    const remoteSession = sessions.find(
      ({ installationId }) => installationId === "remote-installation",
    );
    if (!remoteSession) throw new Error("Remote session missing");

    for (let attempt = 0; attempt < 2; attempt += 1) {
      await request(server)
        .delete(`/v1/auth/sessions/${remoteSession.id}`)
        .set(clientHeaders)
        .set("authorization", `Bearer ${account.tokens.accessToken}`)
        .expect(204);
    }
    await request(server)
      .get("/v1/auth/me")
      .set("authorization", `Bearer ${remote.accessToken}`)
      .expect(401);
    await fromInstallation(
      request(server).post("/v1/auth/refresh"),
      "remote-installation",
    )
      .send({ refreshToken: remote.refreshToken })
      .expect(401);
    await request(server)
      .get("/v1/auth/me")
      .set("authorization", `Bearer ${account.tokens.accessToken}`)
      .expect(200);
  });

  it("atomically revokes every other active family while the current refresh survives", async () => {
    const account = await registerVerifyLogin();
    const active = await Promise.all(
      ["phone", "tablet", "browser"].map((installation) =>
        loginExisting(account, installation).then((tokens) => ({
          installation,
          tokens,
        })),
      ),
    );
    const alreadyRevoked = await loginExisting(account, "old-device");
    const sessions = responseBody<{ sessions: SessionDto[] }>(
      await request(server)
        .get("/v1/auth/sessions")
        .set("authorization", `Bearer ${account.tokens.accessToken}`)
        .expect(200),
    ).sessions;
    const oldSession = sessions.find(
      ({ installationId }) => installationId === "old-device",
    );
    if (!oldSession) throw new Error("Old session missing");
    await request(server)
      .delete(`/v1/auth/sessions/${oldSession.id}`)
      .set(clientHeaders)
      .set("authorization", `Bearer ${account.tokens.accessToken}`)
      .expect(204);

    const result = await request(server)
      .post("/v1/auth/sessions/revoke-others")
      .set(clientHeaders)
      .set("authorization", `Bearer ${account.tokens.accessToken}`)
      .expect(200);
    expect(responseBody<{ revokedCount: number }>(result).revokedCount).toBe(3);
    await request(server)
      .post("/v1/auth/sessions/revoke-others")
      .set(clientHeaders)
      .set("authorization", `Bearer ${account.tokens.accessToken}`)
      .expect(200)
      .expect({ revokedCount: 0 });

    for (const remote of active) {
      await request(server)
        .get("/v1/auth/me")
        .set("authorization", `Bearer ${remote.tokens.accessToken}`)
        .expect(401);
      await fromInstallation(
        request(server).post("/v1/auth/refresh"),
        remote.installation,
      )
        .send({ refreshToken: remote.tokens.refreshToken })
        .expect(401);
    }
    await fromInstallation(
      request(server).post("/v1/auth/refresh"),
      "old-device",
    )
      .send({ refreshToken: alreadyRevoked.refreshToken })
      .expect(401);
    await request(server)
      .get("/v1/auth/me")
      .set("authorization", `Bearer ${account.tokens.accessToken}`)
      .expect(200);
    await fromClient(request(server).post("/v1/auth/refresh"))
      .send({ refreshToken: account.tokens.refreshToken })
      .expect(200);
  });

  it("invalidates older verification tokens and rejects expired action tokens", async () => {
    const userEmail = `${randomUUID()}@example.com`;
    const registration = await fromClient(
      request(server).post("/v1/auth/register"),
    )
      .send({
        email: userEmail,
        password: "correct-horse-battery-staple",
      })
      .expect(202);
    const firstToken = extractOpaqueToken(email.messages.at(-1)!);
    const proof = responseBody<{ registrationProof: string }>(
      registration,
    ).registrationProof;

    await fromClient(request(server).post("/v1/auth/email/resend-verification"))
      .send({ email: userEmail, registrationProof: proof })
      .expect(202);
    const replacementToken = extractOpaqueToken(email.messages.at(-1)!);
    expect(replacementToken).not.toBe(firstToken);
    await fromClient(request(server).post("/v1/auth/email/verify"))
      .send({ token: firstToken, registrationProof: proof })
      .expect(400);

    await dataSource.query(
      "UPDATE registration_attempts SET expires_at = now() - interval '1 minute' WHERE verification_token_id = $1",
      [replacementToken.split(".")[0]],
    );
    await fromClient(request(server).post("/v1/auth/email/verify"))
      .send({ token: replacementToken, registrationProof: proof })
      .expect(400);
    await fromClient(request(server).post("/v1/auth/email/verify"))
      .send({ token: "malformed", registrationProof: proof })
      .expect(400);
  });

  it("serializes simultaneous refresh and revokes the family on replay", async () => {
    const account = await registerVerifyLogin();
    const responses = await Promise.all([
      fromClient(request(server).post("/v1/auth/refresh")).send({
        refreshToken: account.tokens.refreshToken,
      }),
      fromClient(request(server).post("/v1/auth/refresh")).send({
        refreshToken: account.tokens.refreshToken,
      }),
    ]);

    expect(responses.map(({ status }) => status).sort()).toEqual([200, 401]);
    const successful = responses.find(({ status }) => status === 200)!;
    const successfulTokens = responseBody<AuthTokensDto>(successful);
    await fromClient(request(server).post("/v1/auth/refresh"))
      .send({ refreshToken: successfulTokens.refreshToken })
      .expect(401);
    const session = await dataSource.query<{ revoked_reason: string }[]>(
      "SELECT revoked_reason FROM auth_sessions LIMIT 1",
    );
    expect(session[0]?.revoked_reason).toBe("refresh_replay");
  });

  it("binds refresh sessions to the installation that created them", async () => {
    const account = await registerVerifyLogin();
    await request(server)
      .post("/v1/auth/refresh")
      .set({ ...clientHeaders, "x-installation-id": "another-installation" })
      .send({ refreshToken: account.tokens.refreshToken })
      .expect(401);
    await fromClient(request(server).post("/v1/auth/refresh"))
      .send({ refreshToken: account.tokens.refreshToken })
      .expect(401);

    const session = await dataSource.query<{ revoked_reason: string }[]>(
      "SELECT revoked_reason FROM auth_sessions LIMIT 1",
    );
    expect(session[0]?.revoked_reason).toBe("installation_mismatch");
  });

  it("converges concurrent registration on one normalized email", async () => {
    const userEmail = `${randomUUID()}@example.com`;
    const requests = [0, 1].map(() =>
      fromClient(request(server).post("/v1/auth/register")).send({
        email: userEmail.toUpperCase(),
        password: "correct-horse-battery-staple",
      }),
    );
    const responses = await Promise.all(requests);

    expect(responses.map(({ status }) => status)).toEqual([202, 202]);
    const rows = await dataSource.query<{ count: string }[]>(
      "SELECT count(*) FROM registration_attempts WHERE email_normalized = $1",
      [userEmail],
    );
    expect(rows[0]?.count).toBe("2");
  });

  it("requires explicit Google linking and enforces subject ownership", async () => {
    const account = await registerVerifyLogin();
    const googleToken = "google-token-for-existing-account";
    google.identities.set(googleToken, {
      subject: "google-subject-one",
      email: account.email,
      emailVerified: true,
    });
    await fromClient(request(server).post("/v1/auth/google"))
      .send({ idToken: googleToken, intent: GoogleAuthIntent.Register })
      .expect(409)
      .expect((response) =>
        expect(responseBody<{ code: string }>(response).code).toBe(
          "EXPLICIT_LINK_REQUIRED",
        ),
      );

    const linked = await request(server)
      .post("/v1/auth/google/link")
      .set(clientHeaders)
      .set("authorization", `Bearer ${account.tokens.accessToken}`)
      .send({ idToken: googleToken, currentPassword: account.password })
      .expect(201);
    expect(responseBody<{ googleLinked: boolean }>(linked).googleLinked).toBe(
      true,
    );

    const second = await registerVerifyLogin();
    await request(server)
      .post("/v1/auth/google/link")
      .set(clientHeaders)
      .set("authorization", `Bearer ${second.tokens.accessToken}`)
      .send({ idToken: googleToken, currentPassword: second.password })
      .expect(409);
    const differentGoogleToken = "google-token-for-different-subject";
    google.identities.set(differentGoogleToken, {
      subject: "google-subject-two",
      email: account.email,
      emailVerified: true,
    });
    await request(server)
      .post("/v1/auth/google/link")
      .set(clientHeaders)
      .set("authorization", `Bearer ${account.tokens.accessToken}`)
      .send({
        idToken: differentGoogleToken,
        currentPassword: account.password,
      })
      .expect(409)
      .expect((response) =>
        expect(responseBody<{ code: string }>(response).code).toBe(
          "GOOGLE_IDENTITY_ALREADY_LINKED",
        ),
      );
    await request(server)
      .delete("/v1/auth/google/link")
      .set(clientHeaders)
      .set("authorization", `Bearer ${account.tokens.accessToken}`)
      .send({ currentPassword: account.password })
      .expect(200)
      .expect((response) =>
        expect(
          responseBody<{ googleLinked: boolean }>(response).googleLinked,
        ).toBe(false),
      );
  });

  it("creates Google accounts by subject and prevents unlinking the last method", async () => {
    const googleToken = "google-token-for-new-account";
    google.identities.set(googleToken, {
      subject: "google-subject-new",
      email: `${randomUUID()}@example.com`,
      emailVerified: true,
    });
    const registration = await fromClient(
      request(server).post("/v1/auth/google"),
    )
      .send({ idToken: googleToken, intent: GoogleAuthIntent.Register })
      .expect(200);
    const tokens = responseBody<AuthTokensDto>(registration);
    await fromClient(request(server).post("/v1/auth/google"))
      .send({ idToken: googleToken, intent: GoogleAuthIntent.SignIn })
      .expect(200);
    await request(server)
      .delete("/v1/auth/google/link")
      .set(clientHeaders)
      .set("authorization", `Bearer ${tokens.accessToken}`)
      .send({ currentPassword: "not-a-real-password" })
      .expect(409)
      .expect((response) =>
        expect(responseBody<{ code: string }>(response).code).toBe(
          "LAST_LOGIN_METHOD",
        ),
      );
  });

  it("rejects unverified Google assertions at the verifier boundary", async () => {
    await fromClient(request(server).post("/v1/auth/google"))
      .send({
        idToken: "unknown-google-token",
        intent: GoogleAuthIntent.SignIn,
      })
      .expect(401);
  });

  it("rate limits abuse and never persists request secrets in audit logs", async () => {
    const userEmail = `${randomUUID()}@example.com`;
    const password = "sensitive-password-value";
    const statuses: number[] = [];
    for (let attempt = 0; attempt < 6; attempt += 1) {
      const response = await fromClient(
        request(server).post("/v1/auth/login"),
      ).send({ email: userEmail, password });
      statuses.push(response.status);
    }
    expect(statuses).toEqual([401, 401, 401, 401, 401, 429]);

    const auditRows = await dataSource.query<{ payload: string }[]>(
      "SELECT row_to_json(audit_logs)::text AS payload FROM audit_logs",
    );
    const auditPayload = JSON.stringify(auditRows);
    expect(auditPayload).not.toContain(password);
    expect(auditPayload).not.toContain(userEmail);
  });

  it("enforces profile privacy, friendship transitions, blocking, and taste discovery", async () => {
    const alice = await registerVerifyLogin(`${randomUUID()}@example.com`);
    const bob = await registerVerifyLogin(`${randomUUID()}@example.com`);
    const charlie = await registerVerifyLogin(`${randomUUID()}@example.com`);
    const auth = (token: string): Record<string, string> => ({
      ...clientHeaders,
      authorization: `Bearer ${token}`,
    });

    await request(server)
      .patch("/v1/users/me/profile")
      .set(auth(alice.tokens.accessToken))
      .send({
        publicDisplayName: "Alice",
        publicBio: "Public bio",
        friendsNote: "Friends only",
        privateNote: "Private note",
      })
      .expect(200);
    const owner = await request(server)
      .get("/v1/users/me/profile")
      .set(auth(alice.tokens.accessToken))
      .expect(200);
    const ownerBody = owner.body as { private?: unknown };
    expect(ownerBody.private).toEqual({
      note: "Private note",
      email: alice.email,
    });
    const stranger = await request(server)
      .get(`/v1/users/${alice.tokens.user.id}/profile`)
      .set(auth(charlie.tokens.accessToken))
      .expect(200);
    expect(stranger.body).toEqual({
      id: alice.tokens.user.id,
      public: { displayName: "Alice", bio: "Public bio" },
    });
    expect(JSON.stringify(stranger.body)).not.toContain("Friends only");
    expect(JSON.stringify(stranger.body)).not.toContain("Private note");

    await request(server)
      .post(`/v1/friends/requests/${alice.tokens.user.id}`)
      .set(auth(bob.tokens.accessToken))
      .expect(204);
    const incoming = await request(server)
      .get("/v1/friends/requests/incoming")
      .set(auth(alice.tokens.accessToken))
      .expect(200);
    const incomingBody = incoming.body as Array<{
      otherUserId: string;
      status: string;
    }>;
    expect(incomingBody[0]).toMatchObject({
      otherUserId: bob.tokens.user.id,
      status: "pending",
    });
    await request(server)
      .post(`/v1/friends/requests/${incomingBody[0]!.otherUserId}/accept`)
      .set(auth(alice.tokens.accessToken))
      .expect(204);
    const friend = await request(server)
      .get(`/v1/users/${alice.tokens.user.id}/profile`)
      .set(auth(bob.tokens.accessToken))
      .expect(200);
    const friendBody = friend.body as {
      friends?: unknown;
      private?: unknown;
    };
    expect(friendBody.friends).toEqual({ note: "Friends only" });
    expect(friendBody.private).toBeUndefined();
    const friends = await request(server)
      .get("/v1/friends")
      .set(auth(alice.tokens.accessToken))
      .expect(200);
    expect(friends.body).toHaveLength(1);

    await request(server)
      .post(`/v1/friends/requests/${charlie.tokens.user.id}`)
      .set(auth(alice.tokens.accessToken))
      .expect(204);
    await request(server)
      .delete(`/v1/friends/requests/${charlie.tokens.user.id}/cancel`)
      .set(auth(alice.tokens.accessToken))
      .expect(204);
    await request(server)
      .post(`/v1/friends/requests/${alice.tokens.user.id}`)
      .set(auth(charlie.tokens.accessToken))
      .expect(204);
    await request(server)
      .post(`/v1/friends/requests/${charlie.tokens.user.id}/reject`)
      .set(auth(alice.tokens.accessToken))
      .expect(204);

    for (const value of [" Radiohead ", "rock"]) {
      await request(server)
        .post("/v1/preferences")
        .set(auth(alice.tokens.accessToken))
        .send({ kind: value === "rock" ? "genre" : "artist", value })
        .expect(201);
    }
    await request(server)
      .post("/v1/preferences")
      .set(auth(alice.tokens.accessToken))
      .send({ kind: "artist", value: "radiohead" })
      .expect(201);
    const alicePreferences = await request(server)
      .get("/v1/preferences")
      .set(auth(alice.tokens.accessToken))
      .expect(200);
    const preferenceBody = alicePreferences.body as { artists?: unknown };
    expect(preferenceBody.artists).toEqual(["Radiohead"]);
    await request(server)
      .post("/v1/preferences")
      .set(auth(bob.tokens.accessToken))
      .send({ kind: "artist", value: "radiohead" })
      .expect(201);
    const discovery = await request(server)
      .get("/v1/users/discovery/taste")
      .set(auth(alice.tokens.accessToken))
      .expect(200);
    const discoveryBody = discovery.body as Array<Record<string, unknown>>;
    expect(discoveryBody[0]).toMatchObject({
      id: bob.tokens.user.id,
      sharedCount: 1,
      overlapScore: 0.5,
    });
    expect(JSON.stringify(discoveryBody[0])).not.toContain("Radiohead");

    await request(server)
      .post(`/v1/friends/blocks/${charlie.tokens.user.id}`)
      .set(auth(alice.tokens.accessToken))
      .expect(204);
    await request(server)
      .get(`/v1/users/${alice.tokens.user.id}/profile`)
      .set(auth(charlie.tokens.accessToken))
      .expect(404);
    await request(server)
      .post(`/v1/friends/requests/${alice.tokens.user.id}`)
      .set(auth(charlie.tokens.accessToken))
      .expect(409);
    const blocked = await request(server)
      .get("/v1/friends/blocks")
      .set(auth(alice.tokens.accessToken))
      .expect(200);
    const blockedBody = blocked.body as Array<{ id: string }>;
    expect(blockedBody[0]!.id).toBe(charlie.tokens.user.id);
    await request(server)
      .delete(`/v1/friends/blocks/${charlie.tokens.user.id}`)
      .set(auth(alice.tokens.accessToken))
      .expect(204);
    await request(server)
      .delete(`/v1/friends/${bob.tokens.user.id}`)
      .set(auth(alice.tokens.accessToken))
      .expect(204);
    await request(server)
      .get(`/v1/users/${alice.tokens.user.id}/profile`)
      .expect(401);
    await request(server)
      .get("/v1/users/not-a-uuid/profile")
      .set(auth(alice.tokens.accessToken))
      .expect(400);
    await request(server)
      .post("/v1/friends/requests/not-a-uuid")
      .set(auth(alice.tokens.accessToken))
      .expect(400);
    await request(server)
      .post("/v1/friends/blocks/not-a-uuid")
      .set(auth(alice.tokens.accessToken))
      .expect(400);
  });

  it("serializes friendship and preference mutations per PostgreSQL user pair", async () => {
    const alice = await registerVerifyLogin(`${randomUUID()}@example.com`);
    const bob = await registerVerifyLogin(`${randomUUID()}@example.com`);
    const auth = (token: string): Record<string, string> => ({
      ...clientHeaders,
      authorization: `Bearer ${token}`,
    });
    const [first, second] = await Promise.all([
      request(server)
        .post(`/v1/friends/requests/${bob.tokens.user.id}`)
        .set(auth(alice.tokens.accessToken)),
      request(server)
        .post(`/v1/friends/requests/${alice.tokens.user.id}`)
        .set(auth(bob.tokens.accessToken)),
    ]);
    expect([first.status, second.status].every((status) => status < 500)).toBe(
      true,
    );
    const friendship = await request(server)
      .get("/v1/friends")
      .set(auth(alice.tokens.accessToken))
      .expect(200);
    expect(friendship.body).toHaveLength(1);
    const friendshipBody = friendship.body as Array<{ otherUserId: string }>;
    expect(friendshipBody[0]!.otherUserId).toBe(bob.tokens.user.id);

    const duplicateAdds = await Promise.all(
      Array.from({ length: 8 }, (_, index) =>
        request(server)
          .post("/v1/preferences")
          .set(auth(alice.tokens.accessToken))
          .send({
            kind: "artist",
            value: index === 0 ? "Radiohead" : " radiohead ",
          }),
      ),
    );
    expect(duplicateAdds.every((response) => response.status < 500)).toBe(true);
    const preferences = await request(server)
      .get("/v1/preferences")
      .set(auth(alice.tokens.accessToken))
      .expect(200);
    const preferenceBody = preferences.body as { artists: string[] };
    expect(preferenceBody.artists).toHaveLength(1);
    expect(preferenceBody.artists[0]!.toLowerCase()).toBe("radiohead");

    const carol = await registerVerifyLogin(`${randomUUID()}@example.com`);
    const dave = await registerVerifyLogin(`${randomUUID()}@example.com`);
    const race = await Promise.all([
      request(server)
        .post(`/v1/friends/requests/${dave.tokens.user.id}`)
        .set(auth(carol.tokens.accessToken)),
      request(server)
        .post(`/v1/friends/blocks/${carol.tokens.user.id}`)
        .set(auth(dave.tokens.accessToken)),
    ]);
    expect(race.every((response) => response.status < 500)).toBe(true);
    const postBlockFriends = await request(server)
      .get("/v1/friends")
      .set(auth(carol.tokens.accessToken))
      .expect(200);
    expect(postBlockFriends.body).toHaveLength(0);
    await request(server)
      .delete(`/v1/friends/blocks/${carol.tokens.user.id}`)
      .set(auth(dave.tokens.accessToken))
      .expect(204);
    for (let index = 0; index < 100; index += 1)
      await request(server)
        .post("/v1/preferences")
        .set(auth(bob.tokens.accessToken))
        .send({ kind: "track", value: `track-${index}` })
        .expect(201);
    const limitAdds = await Promise.all(
      Array.from({ length: 10 }, (_, index) =>
        request(server)
          .post("/v1/preferences")
          .set(auth(bob.tokens.accessToken))
          .send({ kind: "track", value: `overflow-${index}` }),
      ),
    );
    expect(limitAdds.every((response) => response.status < 500)).toBe(true);
    const limited = await request(server)
      .get("/v1/preferences")
      .set(auth(bob.tokens.accessToken))
      .expect(200);
    const limitedBody = limited.body as { tracks: string[] };
    expect(limitedBody.tracks).toHaveLength(100);
  });

  it("provides an authoritative DemoProvider catalog, installation, and device flow", async () => {
    const alice = await registerVerifyLogin(`${randomUUID()}@example.com`);
    const auth = (token: string): Record<string, string> => ({
      ...clientHeaders,
      authorization: `Bearer ${token}`,
    });
    const installation = await request(server)
      .post("/v1/installations/me")
      .set(auth(alice.tokens.accessToken))
      .expect(201);
    const installationBody = installation.body as { installationId: string };
    await request(server)
      .post("/v1/installations/me")
      .set(auth(alice.tokens.accessToken))
      .expect(201);
    const installations = await request(server)
      .get("/v1/installations/me")
      .set(auth(alice.tokens.accessToken))
      .expect(200);
    expect(installations.body).toHaveLength(1);
    expect(installationBody.installationId).toBe("integration-installation");

    const concurrentInstallations = await Promise.all(
      Array.from({ length: 10 }, () =>
        request(server)
          .post("/v1/installations/me")
          .set(auth(alice.tokens.accessToken)),
      ),
    );
    expect(
      concurrentInstallations.every((response) => response.status < 500),
    ).toBe(true);

    const connection = await request(server)
      .post("/v1/providers/connections")
      .set(auth(alice.tokens.accessToken))
      .send({ provider: "demo" })
      .expect(201);
    const connectionBody = connection.body as { id: string };
    await request(server)
      .post("/v1/providers/connections")
      .set(auth(alice.tokens.accessToken))
      .send({ provider: "spotify" })
      .expect(503)
      .expect((response) => {
        expect((response.body as { code: string }).code).toBe(
          "PROVIDER_UNSUPPORTED",
        );
      });
    const concurrentConnections = await Promise.all(
      Array.from({ length: 10 }, () =>
        request(server)
          .post("/v1/providers/connections")
          .set(auth(alice.tokens.accessToken))
          .send({ provider: "demo" }),
      ),
    );
    expect(
      concurrentConnections.every((response) => response.status < 500),
    ).toBe(true);
    const listedConnections = await request(server)
      .get("/v1/providers/connections")
      .set(auth(alice.tokens.accessToken))
      .expect(200);
    expect(listedConnections.body).toHaveLength(1);
    const search = await request(server)
      .get("/v1/catalog/tracks/search?q=blue")
      .set(auth(alice.tokens.accessToken))
      .expect(200);
    expect(search.body).toHaveLength(1);
    const searchBody = search.body as Array<{ id: string; title: string }>;
    const track = searchBody[0]!;
    expect(track.title).toBe("Blue Hour");
    const concurrentSearches = await Promise.all(
      Array.from({ length: 10 }, () =>
        request(server)
          .get("/v1/catalog/tracks/search?q=blue")
          .set(auth(alice.tokens.accessToken)),
      ),
    );
    expect(
      concurrentSearches.every((response) => response.status === 200),
    ).toBe(true);
    const concurrentTrackIds = concurrentSearches.map(
      (response) => (response.body as Array<{ id: string }>)[0]!.id,
    );
    expect(new Set(concurrentTrackIds).size).toBe(1);
    expect(
      await dataSource.query(
        `SELECT count(*)::int AS count FROM canonical_tracks`,
      ),
    ).toEqual([{ count: 1 }]);
    expect(
      await dataSource.query(
        `SELECT count(*)::int AS count FROM provider_track_mappings`,
      ),
    ).toEqual([{ count: 1 }]);
    await request(server)
      .get(`/v1/catalog/tracks/${track.id}`)
      .set(auth(alice.tokens.accessToken))
      .expect(200);

    const synced = await request(server)
      .post(`/v1/providers/connections/${connectionBody.id}/devices/sync`)
      .set(auth(alice.tokens.accessToken))
      .expect(200);
    expect(synced.body).toHaveLength(2);
    const syncedBody = synced.body as Array<{
      id: string;
      providerDeviceId: string;
    }>;
    const device = syncedBody[0]!;
    expect(device.providerDeviceId).toMatch(/^demo-device-/);
    const concurrentSyncs = await Promise.all(
      Array.from({ length: 10 }, () =>
        request(server)
          .post(`/v1/providers/connections/${connectionBody.id}/devices/sync`)
          .set(auth(alice.tokens.accessToken)),
      ),
    );
    expect(concurrentSyncs.every((response) => response.status < 500)).toBe(
      true,
    );
    expect(
      await dataSource.query(
        `SELECT count(*)::int AS count FROM playback_devices WHERE connection_id = $1`,
        [connectionBody.id],
      ),
    ).toEqual([{ count: 2 }]);
    const concurrentCommands = await Promise.all(
      Array.from({ length: 10 }, (_, index) =>
        request(server)
          .post(`/v1/playback-devices/${device.id}/commands`)
          .set(auth(alice.tokens.accessToken))
          .send({ action: index % 2 === 0 ? "pause" : "resume" }),
      ),
    );
    expect(
      concurrentCommands.every((response) => response.status === 200),
    ).toBe(true);
    await request(server)
      .get(`/v1/playback-devices/${device.id}`)
      .set(auth(alice.tokens.accessToken))
      .expect(200)
      .expect((response) =>
        expect(["playing", "paused", "stopped"]).toContain(
          (response.body as { playbackStatus: string }).playbackStatus,
        ),
      );
    const played = await request(server)
      .post(`/v1/playback-devices/${device.id}/commands`)
      .set(auth(alice.tokens.accessToken))
      .send({ action: "play", trackId: track.id })
      .expect(200);
    const playedBody = played.body as { playbackStatus: string };
    expect(playedBody.playbackStatus).toBe("playing");
    await request(server)
      .post(`/v1/playback-devices/${device.id}/commands`)
      .set(auth(alice.tokens.accessToken))
      .send({ action: "pause" })
      .expect(200);
    const state = await request(server)
      .get(`/v1/playback-devices/${device.id}`)
      .set(auth(alice.tokens.accessToken))
      .expect(200);
    const stateBody = state.body as { playbackStatus: string };
    expect(stateBody.playbackStatus).toBe("paused");

    const demo = app.get(DemoProvider);
    demo.setFailure("timeout");
    await request(server)
      .post(`/v1/providers/connections/${connectionBody.id}/devices/sync`)
      .set(auth(alice.tokens.accessToken))
      .expect(503);
    demo.setFailure(null);
    const preserved = await request(server)
      .get("/v1/playback-devices")
      .set(auth(alice.tokens.accessToken))
      .expect(200);
    expect(preserved.body as unknown[]).toHaveLength(2);

    const bob = await registerVerifyLogin(`${randomUUID()}@example.com`);
    await request(server)
      .get(`/v1/playback-devices/${device.id}`)
      .set(auth(bob.tokens.accessToken))
      .expect(404);
    await request(server)
      .delete(`/v1/providers/connections/${connectionBody.id}`)
      .set(auth(alice.tokens.accessToken))
      .expect(204);
    await request(server)
      .post(`/v1/playback-devices/${device.id}/commands`)
      .set(auth(alice.tokens.accessToken))
      .send({ action: "pause" })
      .expect(409);
    const connectionSecrets = await dataSource.query<
      Array<Record<string, unknown>>
    >(
      `SELECT encrypted_access_token, encrypted_refresh_token, token_expires_at, status FROM provider_connections WHERE id = $1`,
      [connectionBody.id],
    );
    expect(connectionSecrets).toEqual([
      {
        encrypted_access_token: null,
        encrypted_refresh_token: null,
        token_expires_at: null,
        status: "disconnected",
      },
    ]);
    expect(
      await dataSource.query(
        `SELECT count(*)::int AS count FROM canonical_tracks`,
      ),
    ).toEqual([{ count: 1 }]);
    await request(server)
      .post("/v1/providers/connections")
      .set(auth(alice.tokens.accessToken))
      .send({ provider: "demo" })
      .expect(201);
    await request(server)
      .post(`/v1/providers/connections/${connectionBody.id}/devices/sync`)
      .set(auth(alice.tokens.accessToken))
      .expect(200);
    await request(server)
      .post(`/v1/playback-devices/${device.id}/commands`)
      .set(auth(alice.tokens.accessToken))
      .send({ action: "resume" })
      .expect(200);
  });

  it("isolates DemoProvider playback state by provider connection", async () => {
    const alice = await registerVerifyLogin(`${randomUUID()}@example.com`);
    const bob = await registerVerifyLogin(`${randomUUID()}@example.com`);
    const auth = (token: string): Record<string, string> => ({
      ...clientHeaders,
      authorization: `Bearer ${token}`,
    });
    const connect = async (token: string): Promise<{ id: string }> => {
      const response = await request(server)
        .post("/v1/providers/connections")
        .set(auth(token))
        .send({ provider: "demo" })
        .expect(201);
      return response.body as { id: string };
    };
    const aliceConnection = await connect(alice.tokens.accessToken);
    const bobConnection = await connect(bob.tokens.accessToken);
    const [aliceDevices, bobDevices] = await Promise.all([
      request(server)
        .post(`/v1/providers/connections/${aliceConnection.id}/devices/sync`)
        .set(auth(alice.tokens.accessToken))
        .expect(200),
      request(server)
        .post(`/v1/providers/connections/${bobConnection.id}/devices/sync`)
        .set(auth(bob.tokens.accessToken))
        .expect(200),
    ]);
    const aliceDevice = (
      aliceDevices.body as Array<{ id: string; providerDeviceId: string }>
    ).find((device) => device.providerDeviceId === "demo-device-living-room")!;
    const bobDevice = (
      bobDevices.body as Array<{ id: string; providerDeviceId: string }>
    ).find((device) => device.providerDeviceId === "demo-device-living-room")!;
    const search = await request(server)
      .get("/v1/catalog/tracks/search?q=blue")
      .set(auth(alice.tokens.accessToken))
      .expect(200);
    const trackId = (search.body as Array<{ id: string }>)[0]!.id;
    await request(server)
      .post(`/v1/playback-devices/${aliceDevice.id}/commands`)
      .set(auth(alice.tokens.accessToken))
      .send({ action: "play", trackId })
      .expect(200);
    await request(server)
      .get(`/v1/playback-devices/${bobDevice.id}`)
      .set(auth(bob.tokens.accessToken))
      .expect(200)
      .expect((response) =>
        expect(
          (response.body as { playbackStatus: string }).playbackStatus,
        ).toBe("stopped"),
      );
    await request(server)
      .post(`/v1/playback-devices/${bobDevice.id}/commands`)
      .set(auth(bob.tokens.accessToken))
      .send({ action: "play", trackId })
      .expect(200);
    await request(server)
      .get(`/v1/playback-devices/${aliceDevice.id}`)
      .set(auth(alice.tokens.accessToken))
      .expect(200)
      .expect((response) =>
        expect(
          (response.body as { playbackStatus: string }).playbackStatus,
        ).toBe("playing"),
      );

    const service = app.get(ProvidersService);
    const changedMetadata: ProviderTrack = {
      providerTrackId: "demo-track-blue-hour",
      title: "Changed title from provider",
      artists: ["Different artist"],
      durationMs: 999,
      explicit: true,
    };
    const resolved = await service.resolveCanonical("demo", changedMetadata);
    expect((resolved as { id: string }).id).toBe(trackId);
    expect(
      await dataSource.query(
        `SELECT count(*)::int AS count FROM canonical_tracks`,
      ),
    ).toEqual([{ count: 1 }]);
  });
});
