# Music Room code/configuration security review

Reviewed 2026-10-11 for Milestone 9 Pass B. This is an OWASP-oriented review of the
implemented Music Room code, configuration, migrations, and automated evidence. It is
not a penetration test and makes no claim about infrastructure outside this repository.

Status meanings:

- **PASS** — implemented and directly exercised by automated evidence.
- **MITIGATED** — a control materially reduces the risk, with an explicit residual.
- **KNOWN LIMITATION** — accepted scope or deployment constraint requiring operational
  treatment or future work.

## Authentication

| Status | Review item | Concrete code/evidence |
|---|---|---|
| PASS | Account enumeration | Registration and reset return stable generic responses in `AuthService`; `auth.integration.spec.ts` compares known/unknown behavior. Structured errors do not add account detail. |
| PASS | Credential brute force | `RateLimitService` uses Redis/HMAC subjects with endpoint policies for register, resend, login, reset, Google, link/unlink, and refresh. Exact boundary/reset/shared-counter tests live in `rate-limit.service.spec.ts`. |
| PASS | Password storage | `PasswordHasherService` uses Argon2id; plaintext appears only at DTO/service verification boundaries and is prohibited by audit redaction tests. |
| PASS | Verification/reset tokens | `OpaqueTokenService` stores only hashes; tokens are bounded, expiring, single-use, superseded where required, and excluded from logs/audits. PostgreSQL lifecycle tests cover reuse and expiry. |
| PASS | Google authentication/linking | `GoogleTokenVerifierService` validates provider identity. `AuthService.linkGoogle` and `unlinkGoogle` require a recent Music Room session and current password; subject ownership and last-login-method tests remain green. |

## Sessions and devices

| Status | Review item | Concrete code/evidence |
|---|---|---|
| PASS | Refresh rotation and replay | `SessionService.refresh` locks the token/session, rotates once, and revokes the family on reuse. PostgreSQL concurrency and Socket.IO replay tests prove the rotated access/refresh pair and live socket all fail afterward. |
| PASS | Session fixation resistance | Every successful login creates a new server UUID session and new opaque refresh token. Caller-supplied installation metadata cannot select a session ID or token. |
| PASS | Remote revocation | `DELETE /v1/auth/sessions/:sessionId` locks only an owned session, is repeat-safe, revokes its active refresh token, and invalidates its access token through the live-session guard. Horizontal IDs return `SESSION_NOT_FOUND`. |
| PASS | Sign out everywhere else | `POST /v1/auth/sessions/revoke-others` locks and revokes every other active owned family in one transaction. The current session and refresh token survive. This subtractive security action relies on the current authenticated session rather than an extra password; it changes no credential/login method and is audited as `auth.sessions_revoke_others`. |
| PASS | Session list privacy | `SessionService.toSessionDto` explicitly serializes only user-facing metadata plus server-derived `current` and `status`. Tests reject cross-user rows and token/hash/IP/provider/internal fields. |
| PASS | Exact-session realtime revocation | The common revocation primitive commits `auth.session_revoked` to `outbox_events`. `VoteEventsGateway.emitCommitted` targets only matching `sessionId`, emits a secret-free code, and disconnects it. Two-socket evidence proves the sibling session continues receiving events. |
| PASS | Password reset global revocation | Password change, reset-token consumption, all-session revocation, refresh-token revocation, audit, and outbox records share one transaction. Tests prove old REST/refresh/socket access fails and a new-password login succeeds. |
| PASS | Flutter invalidation behavior | `AuthenticatedHttpClient`, `AuthController.invalidateFromTransport`, and `RealtimeAuthLifecycle` converge replay/invalid/revoked outcomes on one idempotent secure-storage clear. Track Vote, playlist, and control clients stop reconnecting after `auth.session_revoked`. Flutter tests prove one refresh attempt, one invalidation, and no loop. |
| MITIGATED | Installation binding | Refresh use must present the session's installation ID and mismatch revokes the family. Installation/device labels remain client assertions, not hardware attestation, so they are telemetry and consistency binding rather than proof of device identity. |

## Authorization

| Status | Review item | Concrete code/evidence |
|---|---|---|
| PASS | Profiles, friends, and blocks | `SocialService` applies owner/friend/public projections, canonical friendship locking, bilateral block precedence, and concealment. PostgreSQL policy/race tests cover horizontal access. |
| PASS | Providers and devices | Provider connections and playback devices are user-owned; provider connection/device foreign keys prevent cross-connection substitution. Provider/control integration matrices cover horizontal access. |
| PASS | Track Vote | Event visibility, invitation, voting policy, block checks, canonical tracks, idempotency, and deterministic locked advance are covered by PostgreSQL and socket matrices. |
| PASS | Playlists | Read/edit policy, invitations, bilateral blocks, stable items, revisions, and operation IDs are rechecked under row locks. Two-client and access-revocation suites remain in hosted CI. |
| PASS | Delegated control | Grants bind owner, accepted friend, provider connection, exact device, permissions, expiry, and revocation. Command sequencing/lease/socket suites cover wrong-user/device/permission and access-loss paths. |
| PASS | Audit access | There is no public audit CRUD endpoint. The application can append; a database trigger rejects updates and ordinary deletes. Only `AuditRetentionService` receives the transaction-local retention capability. |

## Input and protocol boundary

| Status | Review item | Concrete code/evidence |
|---|---|---|
| PASS | DTO/unknown-field validation | Global `ValidationPipe` transforms and whitelists while rejecting unknown fields/values. Security integration tests cover unknown and prototype-style JSON. |
| PASS | Body and malformed JSON limits | `bootstrap.ts` caps JSON/form bodies and `bodyParserErrorMiddleware` returns stable `MALFORMED_JSON`/`PAYLOAD_TOO_LARGE` errors. |
| PASS | UUID, pagination, and search limits | UUID route values use `ParseUUIDPipe`; DTO query bounds cap growing reads/search. Invalid/huge values are exercised by security tests rather than interpolated into SQL. |
| PASS | SQL-like input | TypeORM parameters/query-builder bindings keep submitted text as data. Security tests submit SQL-like strings and require a client/auth response rather than a server error. |
| PASS | Structured error redaction | `ApiExceptionFilter` preserves stable domain codes/request IDs while generic 500 responses and logs omit stack, SQL, Redis, JWT, provider, and filesystem detail. |

## Networking

| Status | Review item | Concrete code/evidence |
|---|---|---|
| PASS | CORS | HTTP and Socket.IO use the exact validated `CORS_ALLOWED_ORIGINS` set, credentials are off, and absent origins support native clients. Allowed/rejected/native tests pass. |
| PASS | Proxy trust/IP | `TRUST_PROXY_HOPS=0` is the safe default. Forwarded headers affect `request.ip` only after an explicit validated deployment setting; audits persist only an HMAC IP hash. |
| PASS | Security headers/cache | Helmet supplies CSP, frame, referrer, nosniff, and production HTTPS-only HSTS. Swagger compatibility and auth `no-store` are tested. |
| PASS | WebSocket authentication/origin | `SecureIoAdapter` applies the browser-origin allowlist. The gateway verifies JWT type/email and live session at handshake, join, and delivery; malformed/revoked sockets are tested. |
| KNOWN LIMITATION | Horizontal Socket.IO scaling | The supported deployment is one API process. Shared Redis rate limiting is replica-safe, but a Redis Socket.IO adapter must be installed before multiple API socket processes are supported so exact-session outbox invalidation reaches every process. |

## Secrets, evidence, and dependencies

| Status | Review item | Concrete code/evidence |
|---|---|---|
| PASS | Environment/config secrets | `.env` is ignored; `.env.example` contains no real secrets. Production validation rejects placeholders, weak/distinctness failures, malformed URLs/CORS/proxy/rate/retention settings without printing values. |
| PASS | Logs and audit metadata | Request/audit sanitizers cover nested password/token/secret/authorization/cookie/credential/API-key families. Development/test rejects misuse; production writes `[REDACTED]`. Raw client IP is never persisted. |
| PASS | Provider credentials | `ProviderSecretsService` encrypts provider credentials and confines decrypted material to connection-scoped adapters. DTOs, outbox payloads, errors, and audits expose only canonical IDs/provider-neutral results. |
| PASS | Audit integrity/retention | `HardenAuditImmutability` rejects update/delete; the configured retention transaction deletes only old rows and appends operational evidence. PostgreSQL tests cover the cutoff and surviving rows. |
| PASS | Dependencies | CI runs `npm audit --audit-level=high` as a required independent job. `DEPENDENCY_SECURITY.md` records the remaining moderate parent/tooling paths; there are no ignored high/critical advisories. |

## Residual limitations

- A rooted or otherwise compromised client device can read material available to that
  running app. Short access lifetime, server-side session lookup, remote revocation, and
  secure storage reduce exposure but cannot repair a compromised OS.
- Device/installation labels and GPS are untrusted client claims; neither is hardware
  attestation or proof of physical presence.
- Redis outage uses a bounded per-process rate-limit fallback, temporarily weakening
  cross-instance precision. Operators must alert on degraded readiness/logging.
- PostgreSQL superusers can alter evidence despite application-role immutability.
- No penetration test, external infrastructure review, denial-of-service capacity test,
  or mobile binary reverse-engineering assessment was performed in this pass.

Milestone 9 is complete. Exact-SHA GitHub Actions run 38136628882 passed the hosted
PostgreSQL/Socket.IO suite, dependency audit, Flutter Android/Web builds, repository and
secret checks, and collaboration-load smokes.
