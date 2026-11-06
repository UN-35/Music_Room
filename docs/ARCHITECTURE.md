# Architecture

## 1. Architectural goal

Music Room will be a production-minded **modular monolith** with one authoritative
backend and one Android-first mobile client. This shape preserves clear module
boundaries and transactional correctness without imposing distributed-system overhead
on a student team. It can be split later only if measured load proves a need.

The primary design rules are:

1. PostgreSQL commits define domain truth.
2. Every authorization decision is made on the backend.
3. REST commands/queries are the documented integration contract.
4. Real-time messages announce committed state; they do not bypass REST or invent state.
5. Concurrent writes either serialize safely or return an explicit conflict.
6. External music providers are replaceable adapters, never the domain model.
7. The complete mandatory demo works without external credentials.

## 2. Chosen technology stack

| Concern | Choice | Defensible reason |
|---|---|---|
| Mobile | Flutter/Dart, Android mandatory | One coherent UI codebase, strong Android tooling, widget/integration testing, and a path to iOS/web after the mandatory gate. |
| Mobile architecture | Feature-first modules, Riverpod state, first-party typed HTTP adapter over `http`, secure token storage | Keeps UI, application state, and transport separable without committing generated third-party source. A shared authenticated transport single-flights one refresh across concurrent 401s and retries each request once. The backend OpenAPI contract remains drift-checked. |
| Backend | Current Node.js LTS, TypeScript, NestJS modular monolith | Strong validation/OpenAPI/WebSocket support and one language/runtime for the backend, jobs, tests, and tooling. Nest modules provide boundaries without network hops. |
| HTTP runtime | NestJS default Express adapter | Lowest integration risk and widest Nest middleware compatibility; switch adapters only if load evidence shows HTTP overhead is material. |
| Persistence | PostgreSQL with TypeORM migrations | Transactions, constraints, row/advisory locks, indexes, JSON where justified, and explicit pessimistic-lock support. |
| Ephemeral coordination | Redis | Shared rate-limit counters. Redis loss degrades cross-instance limit precision, not source data; Socket.IO fan-out must be added before horizontally scaling the currently supported single API process. |
| Real time | Socket.IO over WebSocket with authenticated rooms | Reconnection, acknowledgements, room fan-out, and Flutter support. Domain writes remain REST operations. |
| API contract | REST + JSON + OpenAPI 3/Swagger UI | Matches the subject, is easy for third-party developers to inspect, and supports generated clients and contract tests. |
| Email | SMTP adapter; Mailpit locally | Realistic verification/reset flow without sending external email during development. Production SMTP is configuration only. |
| Local runtime | Docker Compose plus a Makefile | A clean clone can restore dependencies and start PostgreSQL, Redis, Mailpit, API, and development tooling predictably. |
| Load test | k6 scripts/container | Versionable scenarios, thresholds, and machine-readable reports for all three services. |
| CI | GitHub Actions | Natural fit for the configured GitHub remote and reproducible lint, test, build, migration, OpenAPI, and secret checks. |

Exact dependency versions will be selected and locked in Milestone 2, not guessed in
architecture documentation. Lockfiles are committed; downloaded libraries and build
outputs are not.

Milestone 2 selected this tested baseline:

| Component | Locked baseline |
|---|---|
| Node.js / npm | Node `>=22 <25` (developed with 24.14.1), npm 11 lockfile |
| Backend | NestJS 11.2.3, TypeScript 5.9.3, TypeORM 0.3.31 |
| Mobile | Flutter 3.47.2, Dart 3.13.2, Android application ID `com.musicroom.app` |
| Local services | PostgreSQL 17.11, Redis 7.4.9, Mailpit 1.30.0 |

These versions are implementation evidence, not a reason for automatic upgrades.
Updates require passing the same lockfile, analysis, test, build, migration, and
OpenAPI checks.

## 3. System context and trust boundaries

```mermaid
flowchart LR
    M[Flutter Android app] -->|HTTPS REST/JSON| A[NestJS API]
    M <-->|WSS committed events| A
    A -->|transactions| P[(PostgreSQL)]
    A -->|shared rate limits| R[(Redis)]
    A -->|SMTP| E[Mailpit or SMTP service]
    A -->|OIDC verification| G[Google Identity]
    A -->|provider adapter| S[Demo provider or Spotify]
```

Trust boundaries:

- The mobile device and all request metadata are untrusted input.
- PostgreSQL is the source of truth for Music Room domain state.
- Redis is disposable and must never be the only copy of a vote, edit, grant, or log.
- Google proves an external identity; it does not issue Music Room sessions directly.
- A music provider reports catalog/device/playback facts but cannot authorize a Music
  Room user or mutate collaborative domain state on its own.

## 4. Backend module boundaries

The deployable API is one process initially, with an optional worker process from the
same codebase. Modules expose application services, not each other's database tables.

| Module | Responsibility |
|---|---|
| `auth` | Registration, verification, login, Google exchange/link, access and refresh sessions, password reset. |
| `users` | Account state and stable identity; profile values live in `profiles` and are filtered by policy. |
| `friends` | Requests, acceptance, removal/blocking, symmetric accepted relationship checks. |
| `profiles` | Small public (`display_name`, `bio`), friends (`note`), and private (`note`) sections. |
| `friendships`, `user_blocks` | One canonical pair row for pending/accepted friendship and directional blocks. |
| `music_preferences` | Provider-neutral normalized genre, artist, and track values; taste similarity query. |
| `catalog` | Canonical tracks and provider references; search/resolve through adapters. |
| `events` | Track Vote events, invitations, visibility, voting policy, proposals, votes, queue advancement. |
| `playlists` | Collaborative playlists, invitations, visibility, edit policy, revisioned item operations. |
| `devices` | Registered mobile installations and provider playback devices. These are distinct concepts. |
| `delegation` | Per-playback-device control grants and serialized control commands. |
| `providers` | Demo and Spotify adapters, encrypted provider tokens, retries/circuit breaking. |
| `realtime` | Authenticated connections, room authorization, post-commit event publication. |
| `audit` | Immutable action/audit records and sanitized mobile telemetry. |
| `notifications` | Transactional outbox, verification/reset email delivery, in-app notifications. |
| `health` | Liveness, readiness, version, dependency checks, and operational metrics. |

No module may send a WebSocket update before its database transaction commits.

## 5. Data ownership and conceptual model

Identifiers are UUIDs generated server-side. Timestamps are stored as UTC. Mutable
resources expose an integer `version`. Important conceptual tables are:

- `users`, `password_credentials`, `external_identities`
- `sessions`, `registration_attempts`, `password_reset_tokens`
- `profiles`, `friendships`, `user_blocks`, `music_preferences`
- `mobile_installations`, `provider_connections`, `playback_devices`
- `tracks`, `track_provider_refs`
- `vote_events`, `event_invitations`, `event_candidates`, `event_votes`
- `playlists`, `playlist_invitations`, `playlist_items`, `playlist_operations`
- `control_grants`, `control_commands`
- `audit_logs`, `outbox_events`

Database constraints carry business invariants where possible: unique external
identity `(provider, subject)`, normalized email uniqueness, one accepted vote per
`(event, candidate, user)`, one candidate per `(event, canonical track)`, unique
operation IDs, and foreign keys for every owned resource.

Sensitive provider refresh tokens and private fields that need recovery are encrypted
at the application layer. Passwords and one-time tokens are not encrypted; they are
one-way hashed. Audit logs never contain passwords, bearer tokens, reset tokens, raw
OAuth assertions, or full private profile payloads.

## 6. API and real-time contract

### REST conventions

- Prefix all endpoints with `/v1`.
- Use nouns and HTTP semantics: `GET`, `POST`, `PATCH`, and `DELETE`.
- Exchange UTF-8 JSON with explicit schemas; use RFC 3339 UTC timestamps.
- Return a common problem document with stable error code, human message, field
  errors, request ID, and optional current resource version.
- Use cursor pagination for growing collections.
- Require `Idempotency-Key` UUIDs on retriable commands such as proposals, votes,
  playlist operations, and control commands.
- Use `ETag`/resource version or request `baseVersion` for optimistic concurrency.
- Document success and error responses in generated OpenAPI 3 and serve Swagger UI
  only in development/evaluation or behind administrator protection.

REST is selected because resources and commands need a stable, inspectable contract
for mobile and third-party integrations. JSON is selected for broad tooling and direct
OpenAPI schema support. WebSocket frames also use versioned JSON envelopes, but they
are a live-delivery optimization rather than a second mutation API.

### Real-time rules

1. The client authenticates the Socket.IO connection with a short-lived access token.
2. Room joins are authorized against current visibility/invitation rules.
3. Mutations arrive through REST and commit in PostgreSQL.
4. An outbox record is committed in the same transaction as the domain change.
5. A publisher emits `{eventId, type, aggregateId, aggregateVersion, occurredAt}`.
6. Clients ignore duplicate/older versions and refetch through REST after a gap or
   reconnect.

This makes reconnects and dropped messages safe. The supported topology has one API
process; adding API replicas requires a Redis Socket.IO adapter so every process sees
each committed invalidation. A client can always reconstruct state from PostgreSQL
through REST.

## 7. Authentication and account lifecycle

### Email/password

- Normalize email for lookup and hash passwords with Argon2id using measured parameters.
- Registration creates an unverified account and sends a random, single-use,
  short-lived verification token. Only its hash is stored.
- Login responses do not reveal whether an email exists. Unverified users receive only
  enough authorization to verify, resend with throttling, or sign out.
- Password-reset requests always return the same public response. A valid single-use,
  expiring token changes the password and revokes existing refresh-token families.

### Google and account linking

- The mobile app performs Google's native authorization flow.
- The backend validates token signature/JWKS, `iss`, intended `aud`, expiry, nonce/code
  binding where applicable, and uses stable Google `sub` as the external key.
- A social registration creates `user` plus `external_identity` transactionally.
- Linking requires an already authenticated Music Room session, recent reauthentication,
  and a fresh Google result. A Google identity already linked elsewhere is rejected.
- Email equality is a hint only and never causes automatic linking.
- Unlinking is refused if it would leave the account without any login method.

### Sessions and device storage

- Access token: signed, short lifetime (target 10-15 minutes), minimal claims.
- Refresh token: high-entropy opaque value, hashed in PostgreSQL, rotated on every use,
  grouped into a token family, and bound to a registered mobile installation.
- Reuse of an already rotated refresh token revokes that family and creates an audit
  alert. Users can list only their own privacy-safe session metadata. The backend marks
  the current session from `principal.sessionId`; Flutter never decodes the JWT.
- A user can revoke one owned family or atomically revoke every other active family.
  The latter deliberately relies on the current live session: it is a subtractive
  security action, changes no login method, preserves the caller, and is audited.
- Every revocation path writes an `auth.session_revoked` row to the existing PostgreSQL
  outbox in the same transaction. The `/events` gateway emits a secret-free code and
  disconnects only sockets whose authenticated `sessionId` matches the aggregate ID.
  Flutter's Track Vote, playlist, and control clients clear credentials through the
  shared `AuthController` and permanently stop reconnecting that socket instance.
- Flutter stores refresh material only in OS-backed secure storage, never preferences or
  logs. Production traffic requires TLS.

## 8. Privacy and authorization model

All policies are default-deny and tested as owner, accepted friend, invited user,
authenticated stranger, and unauthenticated caller.

| Viewer | Public profile | Friends profile | Private profile | Preferences |
|---|---:|---:|---:|---:|
| Owner | Yes | Yes | Yes | Yes |
| Accepted friend | Yes | Yes | No | Public subset only |
| Other authenticated user | Yes | No | No | Public subset only |
| Unauthenticated | No by default | No | No | No |

The three profile sections are separate serialized objects and are omitted entirely
when unauthorized. The current policy is: owner receives public/friends/private;
accepted friends receive public/friends; authenticated strangers receive public only;
blocked users receive not-found; anonymous callers are not accepted by authenticated
profile routes. Friendship is symmetric only in `ACCEPTED` state. A canonical pair
constraint and row lock make mutual requests converge to accepted.
Blocking overrides friendship, invitations, and discovery.

Music preferences use canonical, provider-neutral text values: genres, artists, and
tracks. Input is trimmed and case-folded for uniqueness. Taste discovery compares
`kind:normalized_value` sets; `score = shared_count / max(own_count, other_count)`.
Each user may keep at most 100 preferences across all three kinds. Results expose only
a public summary, score, and shared count, never the matched values.

Friendships use one canonical row per unordered pair. A pending request records its
requester; the recipient may accept or reject, while the requester may cancel. A
second request in the opposite direction atomically promotes the row to accepted.
Blocking is directional, removes the canonical friendship row, and prevents further
requests or discovery in either direction.
Relationship list payloads use `relationshipId` for the database row and
`otherUserId` for mutation routes; clients never need to guess which identifier an
action endpoint expects.

## 9. Service design and concurrency

### 9.1 Music Track Vote

Event state contains visibility (`PUBLIC` default or `PRIVATE`) and voting policy:

- `EVERYONE` default
- `INVITED_ONLY`
- `LOCATION_AND_TIME` with latitude, longitude, radius, UTC start/end, maximum accepted
  coordinate age, and accuracy threshold

Effective permission is the intersection of visibility and voting policy. Owners can
manage their event; private events remain invisible to non-invitees. Server time decides
the time window. Device location is validated but documented as spoofable.

Concurrency strategy:

1. Proposal uses an idempotency key and unique `(event_id, track_id)`. Simultaneous
   proposals for the same track converge on one candidate.
2. Vote insertion uses unique `(event_id, candidate_id, user_id)`. Duplicate retries
   return the existing result; different users can vote concurrently.
3. Candidate count changes use an atomic SQL increment in the same transaction as the
   vote row. A reconciliation test/query can derive counts from votes.
4. Queue order is deterministic: `vote_count DESC, proposed_at ASC, candidate_id ASC`.
5. Advancing to the next track locks the event row with `FOR UPDATE`, selects one top
   queued candidate, marks it playing, advances event revision, and commits once.
6. Socket.IO publishes the new revision after commit.

Hosted PostgreSQL tests cover many users voting for one candidate, different candidates,
duplicate requests, simultaneous proposal of one track, deterministic distinct advances,
vote/advance ordering, and invite/block authorization races.

### 9.2 Music Playlist Editor

Playlist state has visibility (`public` default or `private`) and edit policy (`everyone`
default or `invited_only`). Visibility grants read/discovery; edit policy grants mutation.
Private playlists are concealed as not found from non-invitees. A block between owner and
viewer overrides public visibility and invitations.

Items have stable UUIDs independent of canonical track ID, so duplicate tracks remain
distinct. Integer positions are kept contiguous and unique per playlist. A deferred
PostgreSQL unique constraint allows a transaction to shift positions without an
intermediate collision.

Every metadata, invitation, add, remove, and move mutation requires `baseRevision` and a
`clientMutationId`. Creation starts at revision zero; deletion is terminal and
owner-only. Collaboration writes acquire involved user rows in sorted UUID order, then
lock the playlist row `FOR UPDATE`, then recheck block, invitation, edit policy, and
revision inside the transaction. This matches the social block lock order and gives
revocation an explicit serialization point.

For each write, PostgreSQL returns the stored result for an identical mutation retry;
reusing its ID with a different actor/type/payload is a conflict. A stale revision
returns `409 PLAYLIST_REVISION_CONFLICT` without changing state. The successful edit,
single revision increment, idempotency record, and response snapshot commit atomically.
This favors explainable serialization over a CRDT: competing edits either commit in
lock order or receive a conflict, never silently overwrite each other.

Public playlist discovery uses a deterministic provider-neutral taste projection. It
compares unique normalized user track-title and artist preferences to the playlist's
canonical track titles and artists, returning `100 * shared preferences / preferences`
and the shared count. Ties sort by playlist update time descending and UUID ascending.
Genres are not scored until canonical catalog genre metadata exists; they are not
guessed from provider data or title text.

### 9.3 Music Control Delegation

A playback device belongs to one user and one provider connection. A `control_grant`
is specific to that canonical playback-device row, its provider connection, and one
accepted friend. Permissions are limited to capabilities already present in the provider
boundary: play, pause, resume, stop, and next. Volume is not exposed because the current
provider abstraction has no volume capability. Optional expiry and revocation timestamps
allow the owner to grant different permissions to different friends and revoke immediately.

Grant authorization is re-evaluated for every delegated command while the involved user
rows and grant row are locked. The connection owner, grantee, connection, canonical device,
and provider-device identifier must all match. The grant must be unexpired and unrevoked,
the friendship must still be accepted, and neither user may block the other. Friendship
removal, a block in either direction, expiry, or revocation therefore stops new delegated
commands immediately. Owner-issued commands use the same queue without a grant.

Every command is authorized by the backend and assigned a monotonically increasing
per-device sequence under a `control_device_queues` row lock. The sequence increment,
idempotency record, pending command, and request audit commit together. A worker claims
only the earliest pending command for a device and records a bounded renewable lease.
Locked queue selection uses `SKIP LOCKED`, so separate devices can be claimed and executed
concurrently while one device has at most one in-flight provider call.

The worker commits `PROCESSING` and the lease before calling the provider. The network call
then occurs with no PostgreSQL transaction open. A short completion transaction verifies
the lease token, persists success or a provider-neutral failure, updates observed playback
state, and releases the device queue. A live worker renews its lease. If a worker disappears,
lease recovery marks the ambiguous command failed with `worker_lease_expired` and never
replays it; this is the at-most-once boundary required because the current providers do not
offer an idempotency key. The next sequence may then proceed. This recovers queue progress
without risking duplicate playback side effects.

The accepted provider-neutral failure vocabulary is unavailable, timeout, auth expired,
rate limited, device unavailable, and unsupported command. Failures retain sequence and
history and never rewrite an earlier result or strand later commands. Identical retries by
the same actor and `clientMutationId` return the original command; reusing the identifier
for another device, grant, command, or payload is a conflict.

Provider failure never rewrites history as success. The UI shows pending, applied, or
failed state rather than claiming control optimistically.

Control realtime reuses the same PostgreSQL `outbox_events` table, dispatcher, and
authenticated `/events` Socket.IO namespace as Track Vote and playlists. Grant lifecycle,
command pending/processing/terminal state, and successful playback-state changes are
inserted in the transaction that persists the corresponding state. The dispatcher sees
them only after commit. It never receives provider tokens, lease-owner identifiers, or
credentials. Outbox UUIDs are included as delivery identifiers so clients can discard
at-least-once duplicates.

For command and playback events, delivery resolves the canonical device and provider
connection again for each connected socket. The owner is authorized directly; a grantee
must still have an exact-device active grant, accepted friendship, and no block in either
direction. Grant lifecycle and social access-loss notices are sent only to the named owner
and grantee so an already-open client can immediately remove stale controls. Revoked,
expired, blocked, and removed friends receive no later command or device-state events.
This narrow lifecycle exception is intentional: authorization may already be gone when
the revocation/access-loss row is dispatched, so applying ordinary live-grant checks
would prevent the affected grantee from learning that controls must disappear. Those
notices contain only grant/device and participant identifiers, permissions, timestamps,
and a stable loss reason. They contain no playback state, command history, provider
connection secrets, access or refresh tokens, raw IP address, or worker lease owner.
Every ordinary command or device-state event still resolves the device and provider
connection and revalidates the exact active grant, friendship, expiry, revocation, and
both block directions at delivery time.

Flutter's Control / Device Sharing area lists owned and shared devices, restricts visible
actions to the exact five provider capabilities, and uses canonical catalog UUIDs for
play. A `clientMutationId` is created once per user intent and retained for an ambiguous
transport retry. Socket events are projections: every notification, access change, and
reconnect triggers a REST resync. Command UI maps durable state to Queued, Processing,
Succeeded, or Failed and explains provider-neutral failure codes, including the
non-replayed `worker_lease_expired` outcome.

## 10. External music provider boundary

Domain code depends on small capabilities rather than one large provider class:

```text
CatalogProvider: searchTracks, resolveTrack
PlaybackProvider: listDevices, getState, executeCommand
PlaylistExportProvider: createExport, applySnapshot
```

`DemoProvider` is the credential-free default when `MUSIC_PROVIDER=demo`. It supplies a small original catalog, simulated
playback devices, deterministic state transitions, controllable failures/latency, and
no credentials. It makes all three services testable offline from external APIs. Any
audio later committed for demos must be original or carry a compatible documented
license; provider metadata alone is sufficient for backend concurrency tests.

The implemented provider module persists canonical artists/tracks, track-artist
relations, and provider-track mappings. Canonical identity is conservative: normalized
title, known duration, and sorted normalized artist names must all match before an
existing canonical track is reused. Mappings enforce unique `(provider,
provider_track_id)` and are never domain identity.

`ProviderRegistry` resolves the adapter from the connection's provider type. The
adapter selected by `MUSIC_PROVIDER` (`demo` or `spotify`) is registered; a disabled provider produces a stable
`PROVIDER_UNSUPPORTED` response. Catalog responses expose only the canonical Music Room
track UUID and metadata. Playback resolves that canonical UUID through the owning
connection's provider mapping before invoking an adapter.

Provider-track IDs are stable adapter identities. Resolution locks the provider/item key,
checks an existing mapping before creating canonical rows, and preserves the mapped
canonical UUID if later provider metadata changes; it never creates an orphan canonical
track or silently remaps the provider ID.

Provider connections are separate from Google authentication identities. Their sensitive
token columns are excluded from ordinary queries and are designed for AES-256-GCM
material using the dedicated `FIELD_ENCRYPTION_KEY`. Mobile installations identify an app
installation, while playback devices identify a provider-owned player through a
connection. They have separate tables, API resources, and mobile labels.

The provider API supports catalog search/resolution, provider connection status,
installation registration, and device synchronization/listing/status. Demo sync marks
missing devices unavailable rather than deleting them. Provider errors map to stable API
errors, and known device rows survive failed sync. Concurrent catalog, connection,
installation, and device writes use PostgreSQL `ON CONFLICT` upserts and re-reads. New
owner and delegated playback workflows use the durable control-command queue; provider
execution is outside its database transactions.

`SpotifyProvider` is implemented as an optional, isolated Web API adapter. See
[Spotify setup](SPOTIFY.md) for local OAuth configuration and device requirements.

- Spotify OAuth is a music-provider connection, separate from Google login.
- User refresh tokens are encrypted server-side; least-privilege scopes are requested.
- Provider calls use timeouts, bounded retry with jitter, circuit breaking, caching of
  safe metadata, and explicit handling of `429`/`Retry-After` and quota errors.
- Music Room playlists remain authoritative. Spotify snapshot IDs are adapter sync
  cursors, not Music Room concurrency versions.
- Device availability, Premium status, restrictions, and provider command failure are
  normal states exposed to the user.

### Spotify feasibility finding (verified 2026-09-07)

Spotify cannot be the mandatory demo dependency:

- Development Mode allows only five authenticated allowlisted users and requires the
  app owner to have Premium. Extended quota applications are limited to qualifying
  organizations and list a 250,000 monthly-active-user threshold.
- Web API rate limits use a rolling 30-second window, while Development Mode also has
  separate quota accounting.
- Playback control requires Premium, relevant scopes, and a usable active device; the
  API explicitly says ordering across Player API endpoints is not guaranteed.
- The Android App Remote SDK requires the Spotify app on the device.
- Spotify policy prohibits non-interactive broadcast and public/business playback use
  cases. A party/event concept therefore needs legal review and cannot imply that one
  Spotify stream is redistributed to participants.

Primary sources:

- [Spotify quota modes](https://developer.spotify.com/documentation/web-api/concepts/quota-modes)
- [Spotify February 2026 Development Mode migration](https://developer.spotify.com/documentation/web-api/tutorials/february-2026-migration-guide)
- [Spotify rate limits](https://developer.spotify.com/documentation/web-api/concepts/rate-limits)
- [Spotify playback endpoint and policy notes](https://developer.spotify.com/documentation/web-api/reference/start-a-users-playback)
- [Spotify Android App Remote prerequisites](https://developer.spotify.com/documentation/android/tutorials/getting-started)
- [Spotify playlist snapshots](https://developer.spotify.com/documentation/web-api/concepts/playlists)
- [Spotify Developer Policy](https://developer.spotify.com/policy)
- [Google OpenID Connect reference](https://developers.google.com/identity/openid-connect/reference)

Provider terms and endpoints are volatile. Recheck these sources before implementing
the adapter and before every public demonstration.

## 11. Mobile architecture and permissions

The Flutter app uses feature directories with four inward layers: presentation,
application/controller, domain model, and data/API adapter. It does not duplicate
backend policy. A first-party HTTP adapter handles the small current REST surface; a
shared authenticated transport owns access-token retry and single-flight refresh
coordination, while `AuthController` owns secure refresh persistence and sign-out. One
real-time gateway merges versioned events into refetched server state.

The authenticated shell has four state-preserving destinations: **Home** promotes Track
Vote, Playlists, and Devices; **Events** owns live voting; **Playlists** owns playlist
collaboration; **Devices** owns playback devices and delegated control. A profile
drawer opened from the top-bar avatar owns identity, friends, subscription state,
sessions, provider connections, backend settings, and sign-out.
`AuthenticatedServices` is a scoped composition owned by this shell. It creates feature
APIs and realtime clients from one `AuthController`, one metadata provider, and one
backend URL, then disposes every live client with the shell. It is deliberately not a
global singleton.

The first-party UI layer centralizes Material 3 theme tokens, spacing, radii, cards,
section headings, status chips, loading/empty/error states, offline/retry banners,
realtime reconnect/resync/access-loss status, and destructive confirmations. Remote
features render safe messages instead of raw exceptions. Network unavailability keeps
local navigation and auth state; only stable invalid-session outcomes invoke the shared
auth invalidation path. Playlist revision conflicts remain explicit, refetch
authoritative state, and say that the attempted edit was not applied.

Permissions are requested just in time:

- Location only when entering/voting in a location-restricted event. Denial explains
  that unrestricted features still work and offers system settings.
- Notifications only when the user enables service updates; denial does not block core
  service use.
- Secure storage holds session material without a broad OS permission.
- Spotify App Remote authorization is requested only when connecting that provider.

`mobile_installation` records app installation ID, platform, manufacturer/model as
reported by the OS, OS version, and application version. `playback_device` represents
a controllable music endpoint and is separately provider-sourced. Conflating these two
would make device-specific grants incorrect.

The backend base URL has an environment/build default and a runtime debug/evaluation
override. A candidate URL must parse and pass its own health check before use. Changing
it warns the user, clears environment-bound session state, validates HTTPS outside local
mode, disposes all old realtime clients, and creates subsequent REST/WebSocket clients
from the same new URL. The runtime override is not persisted by the current design.

Mobile UI evidence has four deliberately separate layers:

1. unit/widget tests exercise state, access loss, permission decisions, and responsive
   layouts at 320x640, 360x800, 412x915, enlarged text, and desktop width;
2. reviewed deterministic goldens cover Welcome/login, Home, Community, Music, Track
   Vote, Playlist, Control, Sessions, and common remote states;
3. `mobile_experience_test.dart` is the deterministic Android UI/platform fixture
   harness and may use controlled repositories;
4. `live_mobile_e2e_test.dart` launches the production application composition and
   uses real HTTP adapters, authenticated Socket.IO clients, PostgreSQL, Redis,
   Mailpit, and DemoProvider data created through public APIs.

The hosted emulator reaches its single host API through `10.0.2.2:3000`. A raw TCP
alias on port 3001 points to the same supported single API process so the backend-switch
flow can prove that REST and realtime move together without introducing an unsupported
multi-process Socket.IO topology. Ephemeral accounts are supplied from a mode-0600
dart-define file under `/tmp` and are never uploaded as CI artifacts. Physical Android
execution remains a separate release-quality evidence gate.

## 12. Audit and device logs

Every first-party Flutter request uses one metadata provider and carries installation
ID, platform, device description, application version, and request ID. Android and
Flutter Web use the same mechanism. Metadata remains untrusted telemetry: malformed or
oversized values are rejected and missing non-first-party values receive explicit
sentinels; none of these headers grants access.

An audit record includes actor (nullable), installation, platform, device, app version,
declared action code, outcome, request/correlation ID, minimal safe metadata, HMAC IP
hash, and server timestamp. Authentication, social, provider, voting, playlist, grant,
and control workflows use a compile-time action catalog; a controller coverage test
fails when a mutation is added without an audit-route declaration. The global error
boundary records declared mutation denials/failures, while domain services record
committed success in the relevant transaction.

Metadata sanitation is recursive and defensive. Keys matching password, token, secret,
authorization, cookie, credential, or API-key families are rejected in development and
test so programmer mistakes fail loudly; production replaces their values with
`[REDACTED]`. Audit IP values are HMAC hashes and raw forwarding headers are never
stored. PostgreSQL triggers reject every audit update and every delete unless the
transaction-local retention capability is enabled by `AuditRetentionService`. That
service deletes only rows older than the configured 365-day default cutoff and appends
one operational evidence row without recursively invoking retention.

## 13. Security and abuse controls

The code-specific asset, boundary, threat, control, and evidence inventory is maintained
in [`THREAT_MODEL.md`](THREAT_MODEL.md).

- CORS allows only exact origins from `CORS_ALLOWED_ORIGINS`; absent origins remain
  valid for native clients, credentialed cookies are disabled, and Socket.IO shares the
  same policy. Production rejects wildcards, HTTP origins, and an HTTP public URL.
- Express does not trust forwarding headers by default. `TRUST_PROXY_HOPS` opts into an
  explicit deployment hop count; trusted edge proxies must replace inbound forwarding
  headers.
- Helmet provides `nosniff`, frame, no-referrer, and a Swagger-compatible same-origin
  CSP. HSTS is production/HTTPS-only. Sensitive auth responses are `no-store`.
- JSON and form bodies default to 64 KiB. Malformed and oversized requests receive the
  structured `MALFORMED_JSON` or `PAYLOAD_TOO_LARGE` contract.
- All errors contain `statusCode`, stable `code`, public `message`, and `requestId`, plus
  deterministic `fieldErrors` for validation. Domain codes are preserved; unexpected
  500 responses and logs omit exception text and stack traces.
- Strict credential policies retain endpoint-specific limits; authenticated mutations,
  reads, and socket authentication use configurable moderate/read/socket classes.
  Redis counters are shared and keyed by an HMAC of safe identity/IP material. A
  `429 RATE_LIMITED` includes the remaining Redis TTL. Redis outage deliberately falls
  back to a bounded process-local counter and emits a degraded-security warning.

- Validate every DTO and reject unknown properties; cap body, page, and batch sizes.
- Parameterize SQL through the ORM/query builder and use database constraints as a
  second line of defense.
- Apply endpoint-specific and identity/IP/device rate limits in Redis, with tighter
  limits for registration, login, resend, reset, Google identity, and refresh flows.
- Use generic account-recovery responses, progressive delays, and temporary targeted
  lockouts without enabling trivial denial-of-service against an account.
- Rotate refresh tokens, detect replay, support device/session revocation, and require
  recent authentication for linking identities or destructive account changes.
- Enforce TLS and secure headers in deployed environments; do not weaken TLS for a
  configurable production URL.
- Encrypt provider credentials/private recoverable fields and keep keys outside the
  database. Redact logs and error responses.
- Prevent horizontal privilege escalation with centralized object policy checks and
  owner/friend/invite/stranger tests for every resource.
- Bound WebSocket joins, validate each message, recheck room authorization on changes,
  and disconnect revoked sessions.
- Use timeouts, response-size limits, allowlisted provider hosts, and circuit breakers
  around external calls.
- Run dependency audit and secret scanning in CI. A leaked secret is rotated and removed
  from use immediately; merely deleting it in a later commit is insufficient.

Residual risks to present honestly: client location spoofing, rooted-device token theft,
traffic floods beyond host capacity, provider outages/terms changes, SMTP deliverability,
and metadata/content licensing mistakes. Mitigations reduce rather than erase them.

## 14. Testing strategy

| Layer | Required tests |
|---|---|
| Domain unit | Visibility/license matrices, friendship, token lifecycle, ranking/tie-break, playlist command validation, grant permissions. |
| Database integration | Migrations/constraints, transactions, row locks, idempotency, outbox, concurrent vote/proposal/advance/edit cases. |
| API e2e | Real PostgreSQL/Redis, authentication lifecycle, object authorization, schema/errors, audit metadata, all three workflows. |
| Contract | Generate OpenAPI and fail CI on drift; validate representative responses; maintain a first-party typed mobile adapter. |
| Provider contract | Run the same adapter suite against DemoProvider and a recorded/stub Spotify HTTP boundary; optional live tests are never CI-required. |
| Real time | Authenticated joins, unauthorized denial, post-commit event, reconnect/gap refetch, duplicate event handling. |
| Mobile | Dart unit tests, widget state tests, golden tests for stable screens, and Android integration tests against local API. |
| Security | Rate-limit, token replay/revocation, account enumeration, ownership matrices, malformed input, log redaction. |
| Load | k6 vote, playlist, control, and mixed scenarios with thresholds and named hardware. |

Tests must be deterministic. Concurrency tests coordinate transactions with barriers;
they do not rely on random sleeps and a lucky scheduler.

The M6-M8 evidence closure runs all six PostgreSQL/Socket.IO suites explicitly (58 tests:
19 identity/provider, 13 vote concurrency, 9 playlist, 7 control, and 10 socket tests).
It also runs two independent authenticated playlist clients through a disconnect,
intervening add/move, revision gap, reconnect, authoritative REST resync, and identical
stable-item convergence. Separate hosted k6 smokes retain expected playlist `409`
conflicts as a named result rather than misclassifying them as transport failures.

## 15. Capacity and load-test method

The project will not claim a user count before measurement. k6 scenarios will model:

- Track Vote: public discovery plus burst votes on same/different tracks and queue reads.
- Playlist Editor: room reads, concurrent non-conflicting/conflicting moves, and reconnects.
- Control Delegation: authorization-heavy commands across many devices with the demo
  provider configured for realistic latency.
- Mixed workload: all three services plus login refresh, profile reads, and WebSockets.

Each report records commit SHA, date, host/cloud type, CPU model/count, RAM, OS, Docker
limits, API process count, PostgreSQL/Redis versions, database size, virtual-user model,
duration, provider mode, and network placement. Initial SLO candidates are under 1%
unexpected errors, p95 reads below 300 ms, p95 writes below 500 ms excluding simulated
provider latency, no lost/duplicate accepted operations, and stable resource usage.
These are hypotheses to validate, not promised results.

Capacity is the highest sustained tested workload meeting correctness and latency/error
thresholds with headroom. Conflict responses expected by playlist optimistic concurrency
are reported separately from failures.

## 16. CI and local bootstrap

Planned clean-clone workflow:

```sh
cp .env.example .env
make bootstrap
make up
make migrate
make test
```

`make bootstrap` invokes package managers from lockfiles; it never downloads code into
tracked vendor directories. Docker images are pinned deliberately. CI jobs will cover:

1. tracked-file/secret scan and dependency lockfile integrity;
2. backend format, lint, typecheck, unit, database integration, and e2e tests;
3. migration from an empty PostgreSQL database;
4. OpenAPI generation and drift validation;
5. Flutter format, analyze, unit/widget tests, and Android debug build;
6. container build and smoke test.

Load tests run manually or on a scheduled dedicated runner so noisy shared CI hardware
does not produce misleading capacity claims.

## 17. Deployment and observability

The first supported topology is one API process, one worker, PostgreSQL, Redis, and an
SMTP service behind TLS termination. Health endpoints distinguish liveness from
readiness. Structured JSON logs include request/correlation IDs but no secrets. Metrics
cover request rate/latency/errors, connection count, transaction conflicts, queue depth,
provider latency/errors, email delivery, and database pool saturation.

PostgreSQL backups and restore rehearsal are required before a production claim.
Horizontal API replicas require Redis Socket.IO fan-out before they are supported; shared
rate limits and the database concurrency strategy are already replica-safe. Scaling is a
measured follow-up, not a reason to introduce microservices now.

## 18. Proposed repository structure

```text
Music_Room/
|-- apps/
|   |-- api/                  # NestJS modular monolith
|   `-- mobile/               # Flutter application (Android mandatory)
|-- packages/                 # Shared backend configuration packages
|-- openapi/
|   `-- music-room.yaml       # Generated and drift-checked API contract
|-- tests/
|   |-- load/                 # k6 scenarios and report template
|   `-- fixtures/             # Legal, non-secret deterministic fixtures
|-- infra/
|   |-- compose.yaml
|   `-- docker/               # Project-authored Dockerfiles/config
|-- docs/
|   |-- REQUIREMENTS.md
|   |-- ARCHITECTURE.md
|   |-- ROADMAP.md
|   `-- DECISIONS.md
|-- .env.example
|-- .gitignore
|-- Makefile
`-- README.md
```

Directories are created only when their milestone contains working, tested content;
the project will not add placeholder-heavy source trees.
