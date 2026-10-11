# Music Room threat model

This document models the implemented Music Room system rather than a generic web
application. PostgreSQL is authoritative; Redis is used only for disposable
coordination and rate-limit counters in the supported single-API-process topology.
Mutations enter through the NestJS REST API, and committed outbox rows drive realtime
notifications.

## Assets and security objectives

| Asset | Required protection in Music Room |
|---|---|
| Email/password credentials | Passwords remain Argon2id hashes and never enter logs or audit metadata. Login and reset responses do not reveal account existence. |
| Refresh sessions | Only token hashes are stored. Rotation, family replay revocation, installation binding, expiry, and explicit revocation are authoritative in PostgreSQL. |
| Verification, reset, and action tokens | High-entropy values are single-use, short-lived, stored as hashes, excluded from rate-limit keys, errors, logs, and audit data. |
| Provider credentials | Connection-scoped provider secrets are encrypted at rest and may reach only the selected provider adapter. They never enter Flutter domain state, realtime payloads, errors, or audit metadata. |
| Private profiles and preferences | Backend serializers enforce owner/friend/public projections. Blocks conceal the resource rather than proving that it exists. |
| Invitations | Event and playlist invitations are scoped to one resource and current relationship/block policy. Revocation changes both REST and Socket.IO access. |
| Playlists | Owner/edit policy, stable item IDs, revisions, and operation idempotency protect visibility and ordered state. |
| Voting events | Visibility, invitation, location/time policy, canonical tracks, idempotency, and row locks protect proposals, votes, and deterministic advance. |
| Device-control grants | A grant binds one owner, accepted friend, provider connection, canonical playback device, permission set, expiry, and revocation state. |
| Control commands | Per-device database sequences, mutation IDs, bounded worker leases, and provider-neutral results preserve order and auditability without holding a provider call inside a transaction. |
| Audit records | HMAC IP hashes and minimized metadata provide append-only security evidence. Application updates/deletes are forbidden; only configured retention may delete expired rows. |

## Trust boundaries

| Boundary | Trust decision |
|---|---|
| Flutter Android | The app uses OS secure storage, but the device, bearer token, location, request ID, installation ID, and all client metadata remain untrusted server input. Browser CORS does not apply. |
| Flutter Web development client | It uses the same REST and Socket.IO authorization as Android. Only explicitly configured development origins receive CORS permission; origin is not authentication. |
| Public HTTP API | TLS terminates here or at an explicitly trusted proxy. DTO validation, body limits, authentication, resource policy, rate limits, structured errors, and audit redaction form the boundary. |
| Socket.IO `/events` namespace | The handshake access token is checked against the live session. Room joins and every delivery are reauthorized; messages are post-commit invalidation/state hints. |
| Redis | Redis is not trusted as domain storage. A shared counter coordinates limits across API instances; outage behavior is documented and a process-local fallback limits rather than exposing secrets. |
| PostgreSQL | PostgreSQL is the source of truth and enforces foreign keys, uniqueness, transactional locks, command sequence constraints, outbox atomicity, and audit immutability. |
| SMTP / Mailpit | Email bodies necessarily receive one-time verification/reset material. Tokens are never logged or audited; Mailpit is development-only. |
| External music providers | Provider responses and errors are untrusted. Adapters map provider IDs and failures into canonical tracks/devices and provider-neutral error codes. Providers never authorize Music Room users. |

## Threat/control/evidence matrix

| Threat and concrete attack | Existing control | Milestone 9 change | Automated evidence |
|---|---|---|---|
| Credential brute force against register/login/reset/Google endpoints | Argon2id, generic login/reset responses, Redis-backed auth counters with hashed subjects | Central endpoint policy catalog, exact `429 RATE_LIMITED`, `Retry-After`, distributed/shared-counter and reset-boundary coverage | Rate-limit service and HTTP security tests cover the exact limit, independent identities/IPs, Redis sharing, and enumeration-equivalent responses. |
| Account enumeration through timing or different errors | Generic registration/reset public responses and common invalid-login response | Apply equivalent policy/error envelopes and redact identifiers from denial metadata | Auth enumeration regression tests compare status, code, and public message. |
| Refresh-token theft or replay | Opaque hashed rotating refresh tokens, installation binding, family revocation on replay | Structured errors and systematic denied/failed audit actions with central secret filtering | Existing PostgreSQL refresh-race/replay tests plus security error/audit assertions. |
| Session theft or use after revocation | Short access-token lifetime and live session lookup in HTTP guard and Socket.IO gateway | Privacy-safe session inventory, server-derived current/status fields, atomic remote/revoke-others operations, and exact-session committed Socket.IO invalidation | PostgreSQL session ownership/status/revocation matrix; exact-session socket, password-reset socket, refresh-replay socket, and Flutter no-reconnect/secure-clear tests. |
| Horizontal access to profiles, events, playlists, grants, commands, or devices | Owner/friend/invite/grant checks, block precedence, exact device/provider binding, concealment where required | Uniform structured 403/404 responses without internal identifiers; audit failed mutation attempts | Existing policy matrices plus targeted horizontal-access and private-resource-concealment tests. |
| Stale or revoked Socket.IO authorization | Session checked at handshake; membership/access revalidated before outbox delivery | Explicit socket connection/auth abuse policy, shared origin allowlist, and `auth.session_revoked` outbox delivery to the exact authenticated session ID | Existing revocation/block/friendship/grant suites plus exact-session logout/reset/replay disconnect and malformed-auth tests. |
| Private event, playlist, or device event leakage | Aggregate-specific audience calculation and per-recipient live policy checks | Preserve lifecycle-only access-change notification semantics; ordinary state still requires live authorization | Existing unrelated-user, wrong-resource, revoked, expired, removed-friend, and either-direction block socket tests. |
| Replay or idempotency abuse | Unique client mutation/operation IDs; vote, playlist, and control database constraints | Moderate distributed mutation limits and consistent conflict errors | Existing concurrency/idempotency integration suites plus HTTP rate-limit boundary tests. |
| Malicious, malformed, unknown, prototype-like, or oversized JSON | DTO whitelist and `forbidNonWhitelisted` | Explicit body limits, stable validation field errors, malformed JSON handling, and generic redacted 500 | Security HTTP tests exercise malformed/oversized/unknown/prototype-style bodies, UUIDs, pagination, and SQL-like text. |
| Forged installation/platform/device/version/request metadata | Metadata is telemetry only and never grants access | One shared validator, bounded safe header syntax, server-generated request ID fallback, and Flutter transport coverage | Metadata unit tests and Flutter adapter tests across auth/social/provider/vote/playlist/control. |
| Proxy and IP spoofing via `X-Forwarded-For` | Audit persists only an HMAC of `request.ip` | Default `trust proxy=false`; production proxy hops require explicit validated configuration | Direct-request tests prove spoofed forwarded headers do not change the hashed source IP unless trust is configured. |
| Secret or implementation leakage through errors/logs/audit | Services avoid raw provider and token data; audit stores IP hashes | Global error filter, request correlation, recursive audit sanitizer, safe unexpected-error logging, security headers, and sensitive-auth `no-store` | Structured 4xx/409/429/500 tests and nested/adversarial audit-redaction tests. |
| Rate-limit bypass across API replicas or scopes | Auth counters use Redis and HMAC subjects | Declared strict/moderate/read/socket policy classes; safe identity/IP-derived keys; deliberate local fallback on Redis outage | Shared Redis-counter, independent-user/IP, reset-window, and socket abuse tests. |
| Provider credential exposure or provider-error confusion | Encrypted connection secrets and connection-scoped adapters; neutral failure enum | Error/audit sanitizers reject or redact credential-shaped metadata and never serialize adapter internals | Provider failure contract tests plus audit/error redaction regressions. |
| Audit tampering or indefinite retention | Audit rows have no public CRUD endpoint | PostgreSQL trigger rejects updates and ordinary deletes; one transaction-scoped retention path deletes only rows older than validated cutoff and writes operational evidence | PostgreSQL migration/integration tests cover insert, rejected update/delete, cutoff deletion, and untouched recent rows. |

## Residual risk and operational assumptions

- A rooted mobile device can steal locally available access material; short access-token
  lifetime and server-side session revocation limit, but cannot eliminate, that risk.
- Client GPS and device labels are telemetry/input, not proof of physical presence or
  device identity. Location voting therefore remains explicitly spoofable.
- A Redis outage weakens cross-instance rate-limit precision. Pass A uses a bounded
  in-process fallback so availability is preserved; operators must treat Redis
  degradation as a security signal and restore it promptly.
- Socket.IO delivery is process-local in the supported one-API-process deployment.
  A Redis Socket.IO adapter is required before horizontal API replicas are supported;
  otherwise one replica could consume an outbox invalidation owned by another replica.
- Configured trusted proxies must strip inbound forwarding headers and append their own.
  Music Room cannot compensate for a proxy incorrectly configured to preserve attacker
  supplied forwarding chains.
- PostgreSQL administrators can alter evidence. The append-only trigger protects the
  application role and ordinary application paths, not a database superuser.
- SMTP and external providers see the minimum information needed for their purpose and
  remain third-party processors outside Music Room's database controls.
