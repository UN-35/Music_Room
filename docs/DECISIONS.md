# Architecture Decision Records

These decisions are accepted for the initial implementation. Each has a concrete
revisit trigger so the team can adapt without architecture by fashion.

## ADR-001: Use a modular monolith

**Status:** Accepted, 2026-09-07

**Decision:** Build one NestJS deployable with explicit domain modules and one optional
worker from the same codebase. Do not begin with microservices.

**Why:** Vote, playlist, invitation, grant, audit, and outbox changes benefit from local
transactions. A small team can test and operate one deployment more reliably, while
module boundaries still support later extraction.

**Consequences:** Modules must not query each other's tables casually. PostgreSQL and
the API remain shared scaling points. Extract a service only if measured independent
scaling or team ownership justifies network and consistency costs.

## ADR-002: Flutter with Android as the mandatory target

**Status:** Accepted, 2026-09-07

**Decision:** Use Flutter for the mobile client and certify Android first.

**Why:** Flutter provides a coherent tested UI codebase and leaves iOS/web possible.
Kotlin/Compose would provide deeper Android integration but makes later platforms a
rewrite; React Native would align languages but adds a JavaScript/native dependency
surface without reducing backend complexity.

**Consequences:** The team must learn Dart and platform permission/lifecycle boundaries.
No web/iOS release work may delay mandatory Android quality. Revisit before bootstrap
only if the team cannot support Flutter tooling on evaluation machines.

## ADR-003: PostgreSQL is authoritative; Redis is disposable

**Status:** Accepted, 2026-09-07

**Decision:** Persist all domain state and audit/outbox data in PostgreSQL. Use Redis
only for shared rate limits and live fan-out/short-lived coordination.

**Why:** PostgreSQL gives constraints, transactions, deterministic locks, and strong
concurrency behavior required by voting and playlist editing. Redis helps multi-process
live delivery but should not become a second truth.

**Consequences:** Redis restart may interrupt live updates, but reconnect/refetch heals
clients and committed state remains intact. Database indexes and pool limits require
measurement. Revisit if measured event fan-out exceeds this topology.

## ADR-004: REST/JSON for state, Socket.IO for committed updates

**Status:** Accepted, 2026-09-07

**Decision:** All commands and queries use versioned REST/JSON documented by OpenAPI.
Socket.IO only authenticates subscriptions and publishes post-commit events.

**Why:** The subject explicitly values REST, JSON, and developer documentation. Keeping
mutations in one contract makes authorization, idempotency, audit, retries, and Swagger
clear. Real-time updates still provide collaborative UX.

**Consequences:** Clients may perform a REST command and then receive its duplicate live
notification, so they must reconcile by aggregate version. Revisit transport only if a
measured need cannot fit this model.

## ADR-005: Serialize playlist writes with revision conflicts

**Status:** Accepted, 2026-09-07

**Decision:** Lock one playlist row per operation, require `baseRevision` and a
`clientMutationId`, use stable item IDs, return the original result for an identical
retry, and reject stale edits with `409`.

**Why:** It guarantees no silent lost update for same-track or different-track races and
is substantially easier to prove than a CRDT or operational transform. Collaborative
playlists are small enough that per-playlist serialization is a reasonable first bound.

**Consequences:** Concurrent editors can see conflicts and must resync/reissue. Playlist
positions are contiguous integers protected by a deferred unique constraint; a playlist
row lock serializes all edits. One very hot playlist has serialized write throughput.
Revisit only if measured conflict rate or latency is unacceptable; do not replace
correctness with last-write-wins.

## ADR-006: Database constraints and locks define vote correctness

**Status:** Accepted, 2026-09-07

**Decision:** Deduplicate candidates/votes with unique constraints, update counters
atomically, use a deterministic ranking, and lock the event when advancing playback.

**Why:** Correctness then holds across API processes and does not depend on in-process
mutexes or timing. Idempotency handles mobile retries without granting extra votes.

**Consequences:** Denormalized vote counts need reconciliation checks. Hot events can
contend on candidate/event rows and must be load-tested. Revisit the counter strategy
only with measured evidence and equivalent correctness tests.

## ADR-007: Queue and serialize control per playback device

**Status:** Accepted, 2026-09-07

**Decision:** Authorize/persist commands with per-device sequence numbers, then execute
them through a leased worker that permits one in-flight provider command per device.
Commit the processing lease before the provider call and complete the command in a new
transaction afterward. Recover an expired ambiguous execution as failed without replay.

**Why:** Provider endpoints can reorder or fail commands, and network calls must not sit
inside long database transactions. Durable command state gives clear pending/success/
failure UX and recovery.

**Consequences:** Control adds small queue latency and worker complexity. Different devices
can progress concurrently, but one hot device is intentionally serialized. Because the
current adapters expose no provider idempotency key, replay after a crash could duplicate
a side effect; the worker therefore chooses at-most-once execution and terminally fails an
expired in-flight command so the queue can advance. Revisit retry of ambiguous commands
only when an adapter provides a durable idempotency contract.

## ADR-008: Provider-neutral domain with mandatory DemoProvider

**Status:** Accepted, 2026-09-07

**Decision:** Define catalog, playback, and playlist-export capabilities. Ship a
credential-free deterministic DemoProvider as mandatory; keep Spotify optional and
disabled in the mandatory path.

**Why:** As verified on 2026-09-07, Spotify Development Mode permits only five
allowlisted authenticated users, requires a Premium app owner, has separate quota/rate
limits, requires Premium/active devices for playback, and restricts broadcast/public
use. Depending on it would make CI and peer evaluation fragile and may conflict with
the event scenario.

**Consequences:** Provider mappings and eventual export sync require explicit models.
The demo must be honest about simulated playback and media licensing. Canonical tracks
and playback devices are Music Room records; provider IDs exist only in adapter mapping,
connection, and device records. Provider credentials use the dedicated
`FIELD_ENCRYPTION_KEY` with AES-256-GCM and are never returned to mobile. Recheck
Spotify's official policy and API immediately before adapter work or demonstration.

## ADR-009: Google OIDC plus first-party email/password

**Status:** Accepted, 2026-09-07

**Decision:** Meet social authentication/linking with Google. The backend validates the
OIDC result and issues its own short access/rotating refresh sessions. Never auto-link
accounts solely by matching email.

**Why:** Stable provider subject IDs and backend session ownership prevent the mobile
SDK from becoming the application's authority. Explicit linking avoids account takeover
when emails change or identities collide.

**Consequences:** Google client configuration is needed for the social-auth evaluation,
but email/password remains independently usable. A mocked Google boundary covers CI;
manual live verification is required before release.

## ADR-010: Separate visibility from action licenses

**Status:** Accepted, 2026-09-07

**Decision:** Visibility controls discovery/read access; event voting, playlist editing,
and device control use separate policy/grant checks. Effective permission is the
intersection.

**Why:** This directly represents the subject's independent public/private and license
rules. It prevents an `EVERYONE` action policy from exposing a private resource.

**Consequences:** Policy matrices are larger and must be centralized/tested. Owner
administration is explicit and does not imply public discovery.

## ADR-011: Reliable post-commit events through a database outbox

**Status:** Accepted, 2026-09-07

**Decision:** Commit an outbox event in the same PostgreSQL transaction as each domain
change; publish it asynchronously and let clients repair gaps through REST.

**Why:** Publishing before commit can expose rolled-back state, while publishing only
after commit without an outbox can lose events during a crash. The outbox makes live
delivery retryable without making Redis authoritative.

**Consequences:** The worker must deduplicate/retry and prune delivered records by a
retention policy. Clients still deduplicate by event and aggregate version.

## ADR-012: Gate every bonus behind a mandatory release

**Status:** Accepted, 2026-09-07

**Decision:** No bonus implementation begins until the Milestone 12 mandatory release
passes all requirement, security, concurrency, mobile, and load evidence.

**Why:** The subject explicitly refuses to assess bonuses unless mandatory work is
perfect. Offline sync in particular would multiply conflict complexity before the base
model is proven.

**Consequences:** Bonus ideas remain documented but unimplemented. The team prioritizes
defects, evidence, and explainability over feature count.

## ADR-013: First-party mobile API transport

**Status:** Accepted, 2026-09-08

**Decision:** Keep `openapi/music-room.yaml` and the backend OpenAPI drift check as
the contract authority, but implement the small Flutter transport and DTO mapping in
our own source over the existing `http` package. Do not commit an OpenAPI-generated
Dart client or generator tooling.

**Why:** The 42 subject prohibits committing libraries we did not write. The current
identity surface is small enough for a typed adapter that is reviewable and testable
with `MockClient`, without vendoring generated source.

**Consequences:** Backend contract drift remains a CI failure, while mobile mappings
must be updated deliberately when endpoints change. The adapter contains no authority
or business policy and never persists access tokens.
