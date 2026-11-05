# Music Room

Music Room is an Android-first, connected, collaborative music application for the 42
curriculum. The planned product implements Music Track Vote, Music Playlist Editor, and
Music Control Delegation.

**Current status (2026-11-04):** Milestones 1–9 and 11 are complete. All three services
and the mobile app work end to end; Milestone 10 needs only a green hosted emulator run
and the physical-phone smoke, and Milestone 12 is the release rehearsal.

- **Android:** the fixture and real-backend suites pass 6/6 on an Android 16 emulator
  ([`MOBILE_VALIDATION.md`](docs/MOBILE_VALIDATION.md)).
- **Capacity:** 1,600 simultaneous users across all three services within the SLO
  (p95 22 ms sustained, zero unexpected failures) on an Apple M1 / 8 GiB host
  ([`CAPACITY.md`](docs/CAPACITY.md)).
- **Resilience:** Redis and PostgreSQL outage drills and backup/restore pass
  ([`OPERATIONS.md`](docs/OPERATIONS.md)).
- **Evidence:** every subject requirement mapped to its test and demo step
  ([`EVALUATION.md`](docs/EVALUATION.md)).

## Foundation stack

- Flutter 3.47.2 / Dart 3.13.2, Android target
- Node.js 24, NestJS 11, strict TypeScript, npm lockfile
- TypeORM 0.3 with explicit PostgreSQL migrations and synchronization disabled
- PostgreSQL 17.11, Redis 7.4.9, and Mailpit 1.30.0 through Docker Compose
- REST/JSON with committed OpenAPI and Swagger UI
- Argon2id password hashing, PostgreSQL-backed rotating sessions, and Google OIDC boundary
- GitHub Actions for repository, backend, and Flutter Android validation

PostgreSQL is the required authoritative store. Redis is non-authoritative and may only
support ephemeral coordination, limits, and later WebSocket fan-out. If Redis is down,
readiness reports degradation; PostgreSQL loss makes readiness fail.

## Prerequisites

- Node.js 22-24 and npm
- Flutter 3.47.2 or a compatible stable release, including Android tooling
- Docker with the Compose plugin
- Make and OpenSSL

No third-party library source is committed. `npm ci` and `flutter pub get` restore the
locked dependencies after a clone.

## First setup

```sh
make setup
make infra-up
make migration-run
make backend-dev
```

`make setup` creates an ignored `.env` with random local development secrets and
installs both lockfiles. It never overwrites an existing `.env`.

Once the API starts:

- Liveness: `http://localhost:3000/v1/health`
- Dependency readiness: `http://localhost:3000/v1/health/ready`
- Swagger UI: `http://localhost:3000/docs/`
- OpenAPI JSON: `http://localhost:3000/openapi.json`

Mailpit receives local SMTP on port `1025`; its browser UI is
`http://localhost:8025`.

## Identity development flow

Email/password registration returns a generic response and sends a single-use,
short-lived verification token. The app keeps a separate opaque registration proof for
that attempt in temporary state; both the proof and the email token are required to
activate the exact attempt. With the API running, open Mailpit, copy the token from the
message, and paste it into the mobile verification screen. Verification is POST-only;
there is no state-changing GET shortcut.

Password reset uses the same Mailpit workflow. A successful reset revokes every existing
session and makes all previous reset tokens unusable. Refresh tokens are opaque, rotated
on every use, stored only as hashes in PostgreSQL, and persisted on Android only through
`flutter_secure_storage`; access tokens remain memory-only. Reuse of a rotated refresh
token revokes its complete session family.

Each login creates one PostgreSQL session family with user-facing device metadata. From
**Profile drawer → Settings → Sessions & devices**, a user can distinguish the current
device, inspect active/revoked/expired sessions, revoke one remote session, or sign out
everywhere else while keeping the current session. Revocation atomically disables that
family's active refresh token; every REST request validates the live session, so
existing access tokens also stop immediately. The same committed outbox event targets
the exact Socket.IO session, sends only `AUTH_SESSION_REVOKED`, disconnects it, and
causes Flutter to clear secure credentials without refreshing or reconnecting again.
Password reset and refresh replay use this same revocation primitive.

Google sign-in is enabled only when the mobile build receives
`--dart-define=GOOGLE_SERVER_CLIENT_ID=...` and the backend has matching
`GOOGLE_WEB_CLIENT_ID` or `GOOGLE_ANDROID_CLIENT_ID` configuration. CI uses a verifier
stub and never bypasses production verification. Google accounts are identified by the
verified provider `sub`; an email match never links accounts automatically. Linking an
existing account requires a current password and recent authenticated session.

The backend records sanitized authentication audit metadata from
`x-installation-id`, `x-client-platform`, `x-client-device`, `x-client-app-version`, and
request ID headers. Passwords, access tokens, refresh tokens, action tokens, and raw
Google ID tokens are not stored in audit records.

## API security boundary

Browser access is exact-origin only. `CORS_ALLOWED_ORIGINS` is a comma-separated list
of complete origins; `*` is rejected, production origins must use HTTPS, and requests
without `Origin` remain valid for Android/native clients. Cookies are not used for API
authentication and CORS credentials remain disabled. Socket.IO uses the same allowlist.

The Express peer address is authoritative by default (`TRUST_PROXY_HOPS=0`). Set a
positive hop count only when the deployment is behind that exact number of trusted
proxies and those proxies replace attacker-supplied forwarding headers. Raw addresses
are never persisted: audit records contain only an HMAC IP hash.

Helmet applies content-type, frame, referrer, and content-security policies. HSTS is
enabled only by validated production HTTPS configuration. Auth responses use
`Cache-Control: no-store`, and JSON/form bodies are capped by
`REQUEST_BODY_LIMIT_BYTES` (64 KiB by default). Swagger's same-origin inline assets are
allowed deliberately by the API CSP.

Every API failure has the stable shape below. `fieldErrors` appears only for DTO
validation failures, and unexpected errors never expose stack traces, SQL/Redis/JWT
details, provider data, or paths.

```json
{
  "statusCode": 409,
  "code": "PLAYLIST_REVISION_CONFLICT",
  "message": "Playlist revision is stale.",
  "requestId": "...",
  "fieldErrors": []
}
```

Redis rate limits are shared across API instances and use HMAC-derived subjects rather
than credentials or raw identifiers. Current strict policies are registration 5/hour,
verification resend 3/15 minutes, login 5/minute, reset request 3/15 minutes, reset
completion 5/15 minutes, Google authentication 8/minute, Google link/unlink 5/minute,
and refresh 20/minute. Authenticated mutations default to the configurable moderate
class (60/minute), reads/search/discovery to 180/minute, and Socket.IO authentication to
120/minute per source address. A Redis outage uses a process-local fallback and is logged as degraded; this
preserves availability but temporarily weakens cross-instance precision.

Every mobile action produces an `audit_logs` row carrying the installation ID,
platform, device, and app version (subject V.6). Mutations are recorded by their
services; every authenticated read is recorded as `api.read` with its route template
(never raw query strings); rejected requests are recorded as `denied`/`failed`. Actions
that never reach the API on their own (screen views, app lifecycle, dialogs) are
batched by the app's `TelemetryReporter` to `POST /v1/telemetry/events`, which accepts
anonymous pre-login events but rejects an invalid bearer token. Event names are stable
lowercase codes, so no free text reaches the log. To inspect it during a demo:
`SELECT created_at, action, outcome, platform, device, app_version, metadata FROM
audit_logs ORDER BY created_at DESC LIMIT 20;`

Audit actions come from a closed catalog. Metadata is recursively inspected: sensitive
key families are rejected during development/test and replaced with `[REDACTED]` in
production. PostgreSQL rejects audit-row updates and ordinary deletes. The sole
maintenance path deletes rows older than `AUDIT_RETENTION_DAYS` (365 by default), keeps
surviving rows unchanged, and appends a retention evidence row.

## Mobile health check

Start an Android emulator, then run:

```sh
make mobile-run
```

The emulator default is `http://10.0.2.2:3000`. Override it when needed:

```sh
make mobile-run MOBILE_API_BASE_URL=http://host:port
```

The health screen also accepts a URL at runtime. This directly proves the subject's
requirement that the backend address be configurable for testing. Cleartext HTTP is
allowed only in the Android debug manifest; deployed environments must use HTTPS.

## Common commands

| Command | Purpose |
|---|---|
| `make help` | List supported commands. |
| `make setup` / `make bootstrap` | Create local configuration and restore dependencies. |
| `make infra-up` / `make infra-down` | Start or stop PostgreSQL, Redis, and Mailpit. |
| `make backend-dev` | Run the API in watch mode. |
| `make backend-check` | Format-check, lint, typecheck, test, build, and verify OpenAPI. |
| `make migration-run` | Apply pending TypeORM migrations. |
| `make migration-generate NAME=Name` | Generate a reviewed schema migration. |
| `make openapi-generate` | Regenerate `openapi/music-room.yaml`. |
| `make mobile-check` | Verify Dart format, analysis, and Flutter tests. |
| `make mobile-linux-check` | Run the pinned Linux widget and screenshot reference checks. |
| `make mobile-demo-setup` | Prepare two verified evaluator accounts and DemoProvider fixtures through public APIs. |
| `make mobile-integration DEVICE=<id>` | Run the deterministic M10 Android UI/platform fixture harness. |
| `make mobile-live-integration DEVICE=<id>` | Run real-stack Android E2E after `make mobile-demo-setup`. |
| `make check` | Run every local foundation check. |

Docker execution is intentionally limited to infrastructure. Flutter development runs
on the host so emulators, devices, and hot reload work normally.

## DemoProvider flow

After signing in on the mobile app, open **Settings → Music and devices**. The screen
registers the current app installation, connects the local DemoProvider, searches its
original fixture catalog, synchronizes simulated playback devices, and supports
play/pause/resume. The phone/app installation is shown separately from playback devices;
it is never treated as a speaker or player.

The DemoProvider is deterministic and credential-free. Its failure modes can be
controlled in backend tests for unavailable, timeout, rate-limited, authentication, and
device-unavailable responses. A failed sync preserves the last-known PostgreSQL device
rows and records the provider-neutral error.

Spotify is intentionally disabled in the mandatory path. Current Spotify Development
Mode limits, Premium/playback requirements, rate limits, and policy restrictions make it
unsuitable as a credential-free evaluator dependency. The provider boundary remains
ready for a separately configured adapter after the official documentation is rechecked.

## Mobile evaluator experience

After authentication, one app shell preserves state across **Home**, **Events**,
**Playlists**, and **Devices**. The top-bar avatar opens a profile drawer with Profile,
Friends, Subscription, Settings, and sign-out. Home makes Track Vote, Playlists, and
Control prominent and summarizes backend, account, DemoProvider, and playback-device
readiness without exposing infrastructure internals. All feature APIs and realtime
clients are composed from one `AuthController`, one backend URL, and one metadata
source. A backend change must pass a candidate health check, then signs out the old
environment and disposes its live clients; the runtime override is intentionally not
persisted across app reinstall or restart.

Remote screens share accessible loading, empty, safe-error, offline, reconnecting,
resyncing, access-lost, and conflict states. Transient network loss does not erase the
session, while an authoritative invalid-session response still clears credentials
through the single auth lifecycle. Location is never requested at startup: constrained
Track Vote actions first show a rationale and distinguish denial, permanent denial, and
disabled location services. See [the evaluator demo guide](docs/DEMO_GUIDE.md) for the
credential-free local walkthrough.

Mobile evidence is intentionally split. Unit/widget tests verify state and interaction
boundaries; deterministic goldens cover sign-in, Home, Track Vote, Playlist, Control,
Sessions, and common remote states; the fixture Android
`integration_test` validates platform navigation with controlled clients; and
`live_mobile_e2e_test.dart` launches the production composition against NestJS,
PostgreSQL, Redis, Mailpit, DemoProvider, real sessions, and real Socket.IO. Hosted CI
runs the two Android suites separately from ordinary Flutter Android/Web validation.
Neither emulator suite is represented as physical-phone evidence.

## Track Vote

Track Vote events default to public visibility and the `everyone` policy. Private
events are concealed from non-invitees; `invited_only` and `location_and_time` are
checked by the backend for suggestions and votes. Server time is authoritative and
submitted GPS remains spoofable input. Suggestions contain canonical Music Room track
UUIDs and ranking is vote count descending, creation time ascending, then suggestion
UUID ascending. The authenticated Socket.IO boundary announces committed room changes;
clients should refresh the REST snapshot after reconnect. Delivery is backed by the
startup-managed PostgreSQL outbox dispatcher, which uses bounded `SKIP LOCKED` polling
and at-least-once semantics. Sockets are revalidated before delivery so revoked sessions,
blocks, and removed invitations stop receiving private updates. The credential-free
evaluator path is available from the Track Vote button. Location policies use a fresh
foreground OS location only when needed; GPS spoofing remains a known limitation.

The focused k6 smoke takes temporary credentials and IDs through the environment:

```sh
VOTE_LOAD_USERS=10 make vote-load-setup
. /tmp/music-room-vote-load.env
make vote-load
```

If k6 is unavailable, use the official image:
`docker run --rm -i -e ACCESS_TOKENS -e EVENT_ID -e TRACK_ID -v "$PWD:/work" grafana/k6 run /work/load/vote-track-smoke.js`.

The playlist conflict smoke creates a public collaborative playlist with stable duplicate
items, then races revisioned moves and verifies that every write either commits in order
or returns the explicit stale-revision conflict:

```sh
PLAYLIST_LOAD_USERS=10 make playlist-load-setup
. /tmp/music-room-playlist-load.env
make playlist-load
```

If k6 is unavailable, use the official image:
`docker run --rm -i -e ACCESS_TOKENS -e PLAYLIST_ID -v "$PWD:/work" grafana/k6 run /work/load/playlist-conflict-smoke.js`.

The delegated-control smoke creates two device owners, a grantee, and an unrelated user.
It contends on one device, exercises a second device independently, verifies idempotent
retry, and classifies authorization and mutation conflicts:

```sh
make control-load-setup
. /tmp/music-room-control-load.env
make control-load
```

This setup file contains temporary bearer tokens, is mode `0600`, and must stay outside
the repository. Control events use the existing `/events` Socket.IO namespace and
PostgreSQL outbox. Flutter treats them as invalidation hints and refetches authoritative
REST state after events and reconnects.

## Important structure

```text
apps/api/                  NestJS modular monolith foundation
apps/mobile/               Flutter Android application and identity flow
apps/mobile/lib/src/auth/data/auth_api.dart
                           First-party typed HTTP transport over `http`
infra/compose.yaml         PostgreSQL, Redis, and Mailpit
openapi/music-room.yaml    Generated API contract
scripts/                   Environment and repository checks
docs/                      Requirements, architecture, roadmap, ADRs
```

## Project documents

- [Requirements and traceability](docs/REQUIREMENTS.md)
- [Evaluation evidence map](docs/EVALUATION.md): each requirement, its test, and how to demo it
- [Capacity and load report](docs/CAPACITY.md)
- [Operations runbook](docs/OPERATIONS.md)
- [Architecture](docs/ARCHITECTURE.md)
- [Incremental roadmap](docs/ROADMAP.md)
- [Remaining release checklist](docs/RELEASE_CHECKLIST.md)
- [Mobile validation environments](docs/MOBILE_VALIDATION.md)
- [Architecture decisions](docs/DECISIONS.md)
- [Music Room threat model](docs/THREAT_MODEL.md)
- [Code/configuration security review](docs/SECURITY_REVIEW.md)

Secrets belong only in ignored `.env` files or the deployment secret store. Commit
`.env.example` keys and safe defaults, never real credentials or generated secrets.
