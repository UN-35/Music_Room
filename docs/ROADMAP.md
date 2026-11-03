# Roadmap

## Roadmap rules

- Mandatory behavior comes before every bonus.
- A milestone closes only when its acceptance criteria and required tests pass from a
  clean clone.
- Every schema/API change includes migration, OpenAPI, authorization, audit, and test
  updates in the same milestone.
- External credentials may enrich a demo but may never be required by CI or the
  mandatory evaluation path.
- Milestones should be merged as small reviewable changes, not one final integration.

## Milestone 1 - Requirements and architecture

**What gets built:** Complete subject ledger, architecture, ADRs, provider feasibility
assessment, phased roadmap, secret-safe environment template, and repository guidance.

**Acceptance criteria:** Every mandatory line, warning, evaluation risk, and bonus in
Version 6 is traceable; all three services have an implementation strategy; concurrent
voting/editing is explicit; the plan is internally consistent and contains no app
placeholder code.

**Tests/checks required:** Read the PDF twice against the ledger; inspect Git state;
check internal links, ASCII/text formatting, ignored `.env`, absence of credentials,
and clean staged diff.

**Dependencies:** None.

## Milestone 2 - Reproducible foundation

**What gets built:** NestJS API shell with health/version and generated OpenAPI;
Flutter Android shell with configurable backend URL and health screen; PostgreSQL,
Redis, and Mailpit Compose services; migrations; Make targets; formatting/linting;
GitHub Actions; secret scan; lockfiles.

**Acceptance criteria:** On a documented clean machine, `.env.example` plus one command
downloads dependencies, one command starts infrastructure/API, Swagger shows the health
contract, the Android emulator reaches the configurable API, and no downloaded library
or secret is tracked.

**Tests required:** Backend/mobile unit smoke tests, empty-database migration test,
OpenAPI generation drift test, container health smoke test, Flutter analyze, Android
debug build, and CI run.

**Dependencies:** Milestone 1.

## Milestone 3 - Identity and secure sessions

**What gets built:** Email/password registration, email verification/resend, login,
rotating refresh sessions, logout/revoke, forgot/reset password, Google registration,
authenticated Google account linking/unlinking, mobile secure storage, and Mailpit UI
workflow.

**Acceptance criteria:** Email users cannot enter collaborative features before
verification; reset is non-enumerating and single-use; token replay revokes its family;
Google `sub` is unique; email matching never silently links accounts; users retain at
least one login method; refresh sessions are installation-bound; the real local flow
can be demonstrated through Mailpit without Google credentials.

**Tests required:** Domain/unit tests, real-database token lifecycle tests including
barrier-controlled refresh races, API e2e for happy/error paths, Google boundary
contract stubs, brute-force/rate-limit checks, mobile widget/API adapter flows, and
log-redaction tests. A local Mailpit smoke test covers verification and reset.

**Dependencies:** Milestone 2.

## Milestone 4 - Profiles, privacy, friends, and preferences

**What gets built:** Public/friends/private profile sections, edit screens, friend
request/accept/remove/block, genre/artist/track preferences, and taste-overlap discovery
projection.

**Acceptance criteria:** Owner, accepted friend, stranger, blocked user, and anonymous
responses exactly match the privacy matrix; all fields update from mobile; preferences
remain provider-neutral; blocked users gain no access through invitations.

**Tests required:** Authorization matrix unit and API tests, horizontal-access e2e,
serialization leak test, friendship transition and race tests, preference normalization
and limit tests, deterministic overlap tests, and mobile widget/API adapter tests.

**Dependencies:** Milestone 3.

## Milestone 5 - Provider boundary and devices

**What gets built:** Canonical catalog, provider interfaces, deterministic DemoProvider,
provider connection model with encrypted-token storage, mobile installation registration,
playback-device sync, simulated playback, and explicit provider failure mapping.

**Acceptance criteria:** Search, track resolution, device discovery, and simulated
playback work without internet credentials; domain records contain no Spotify-only
assumptions; provider failures do not corrupt last-known state; provider and mobile
devices are visibly distinct. Spotify remains optional and disabled unless a future
adapter is separately configured and tested.

**Tests required:** Shared provider contract suite, DemoProvider deterministic/failure
tests, encrypted-token tests, provider timeout/429 tests, optional manual Spotify smoke
test, and terms/constraint recheck against official documentation.

**Dependencies:** Milestones 3-4.

## Milestone 6 - Music Track Vote (complete)

**What gets built:** Event creation/discovery/invitations, public/private visibility,
all three voting policies, suggestions, votes, ranked queue, host advance, live updates,
and complete mobile event workflow.

**Acceptance criteria:** Public default and private concealment work; everyone,
invited-only, and location/time voting behave exactly as documented; simultaneous
same-track proposal/votes and different-track votes lose no accepted operation; queue
advance chooses exactly one deterministic winner.

**Tests required:** Policy matrix, server-time/location boundary tests, idempotency,
transactional parallel tests with synchronization barriers, REST/WebSocket e2e, audit
metadata tests, mobile integration, and focused k6 vote burst smoke test.

**Dependencies:** Milestones 4-5. The completed slice includes the event schema,
policy-checked REST API, deterministic queue/advance logic, an independent PostgreSQL
outbox dispatcher, revalidated authenticated Socket.IO room delivery, and a
location-aware mobile workflow. Hosted PostgreSQL tests cover the barrier-controlled
vote/advance/invite/block races and multi-client revocation; the focused vote k6 smoke
passes with no unexpected failures.

## Milestone 7 - Music Playlist Editor (complete)

**Progress:** Complete. Backend/database behavior, authorized realtime notifications,
the Flutter editor, and the playlist conflict workload are implemented and executed.
Two independent authenticated realtime clients prove disconnect, intervening edits,
revision-gap REST resync, and convergence on identical ordered stable-item state. The
final Android physical-device release smoke remains a Milestone 10/12 activity, not a
playlist correctness gap.

**What gets built:** Playlist CRUD/discovery/invitations, public/private visibility,
everyone/invited edit policies, stable playlist items, revisioned add/remove/move,
conflict/resync UX, taste-based discovery, and live multi-user editor.

**Acceptance criteria:** Visibility and edit policy compose correctly; public/default
values are database-backed; every committed edit has one revision; simultaneous same-
or different-item moves either commit in order or return explicit `409`, never silently
overwrite; two emulators converge after reconnect.

**Tests required:** Policy matrix, stable-item/duplicate-track tests, idempotency,
barrier-controlled concurrent add/remove/move tests, WebSocket gap/duplicate/reconnect
tests, two-client mobile integration, and k6 conflict smoke test.

**Dependencies:** Milestones 4-6; it reuses catalog and real-time foundations, not event
domain logic.

## Milestone 8 - Music Control Delegation (complete)

**Progress:** Complete. The backend schema, per-device grant policy, sequenced command
queue, leased worker, provider-neutral failure history, REST contract, authorized
outbox/Socket.IO events, owner/grantee Flutter workflows, and focused control load smoke
are implemented. Hosted PostgreSQL/socket tests prove authorization, sequencing,
different-device concurrency, idempotency, lease recovery, failure progression, races,
and delivery isolation; the control k6 smoke passes with no unexpected failures.

**What gets built:** Per-device friend grants, permission/expiry/revocation controls,
sequenced command queue and worker lease, provider execution/result state, live device
status, and owner/grantee mobile workflows.

**Acceptance criteria:** Grants never apply to another device or friend; revocation and
expiry stop new commands immediately; commands execute in per-device sequence; retries
are idempotent; provider failure is shown and audited; different friends can hold
different permissions concurrently.

**Tests required:** Grant authorization matrix, friendship/revocation race tests,
parallel per-device ordering tests, worker crash/lease recovery, provider failure/timeout,
REST/WebSocket e2e, mobile integration, and focused k6 control smoke test.

**Dependencies:** Milestones 4-5 and real-time/outbox foundation proven in Milestones 6-7.

## Milestone 9 - Audit and security hardening

**Progress:** Complete. Pass A security evidence is green in GitHub Actions run
37967478737 for SHA `a23b5f4826a12eeb283660b469607b1ebb2e5cc5`. Pass B session/device
management, exact-session Socket.IO revocation,
PostgreSQL/Socket.IO integration, dependency audit, repository/secret checks, k6
collaboration smokes, Android, and Web evidence are green in exact-SHA GitHub Actions
run 38136628882 for SHA `b255b98b7e3324b67f4cb8ca963b230b163f39df`.

**What gets built:** Complete mobile-intent telemetry, immutable audit access controls,
retention/redaction, endpoint-specific distributed limits, session/device management,
security headers/config validation, structured error handling, and threat-model evidence.

**Acceptance criteria:** Every mobile workflow emits platform/device/app version;
unauthorized and failed actions are logged safely; secrets/private payloads never appear
in logs; all object access is default-deny; abuse controls return stable errors without
account enumeration.

**Tests required:** Full action-code coverage check, malformed/oversized input, rate
limits, refresh replay, session revocation, WebSocket revocation, privacy matrices,
dependency audit, secret scan, and manual OWASP-oriented review.

**Dependencies:** Milestones 3-8.

## Milestone 10 - Complete mobile experience

**Progress:** Pass A is complete; hosted run 38160250981 is green. Pass B is in
progress. The deterministic Android fixture harness is retained and accurately scoped,
and a separate real-stack Android suite now drives UI login, Track Vote, playlist,
delegated control, backend switching, and exact-session revocation against the public
API, PostgreSQL, Redis, DemoProvider, and authenticated realtime clients. Representative
screen goldens and the automated accessibility/viewport review are in place. Hosted
emulator execution and physical-device smoke remain evidence gates; M10 is not complete.

**What gets built:** Cohesive navigation and visual system across all mandatory flows,
loading/empty/offline-error/reconnect/conflict states, just-in-time permissions,
accessibility, backend switcher, and evaluator-friendly deterministic demo setup.

**Acceptance criteria:** All necessary actions are possible on Android without Swagger
or database access; denial/revocation/provider-outage paths are understandable; text and
controls fit target screens; changing backend changes both REST and real-time clients;
screen-reader labels and touch targets meet platform expectations.

**Tests required:** Widget/golden suite across supported sizes, accessibility checks,
Android integration suite for all three services, denied-permission paths, reconnect,
backend switch, and physical-device smoke test.

**Dependencies:** Milestones 3-9. UI work occurs within earlier slices; this milestone
is the cross-feature polish gate, not a late rewrite.

## Milestone 11 - Capacity, resilience, and operations (complete)

**Progress:** Complete. 1,600 simultaneous users across all three services within the
SLO (p95 22 ms sustained, zero unexpected failures) on an Apple M1 / 8 GiB host, after
fixing three bottlenecks found by the first run; outage and backup/restore drills pass.
See `CAPACITY.md` and `OPERATIONS.md`.

**What gets built:** Final k6 three-service and mixed workloads, metrics/dashboard
instructions, backup/restore rehearsal, provider degradation tests, resource tuning,
capacity report with exact host characteristics, and deployment runbook.

**Acceptance criteria:** A repeatable test names a defensible simultaneous-user capacity
for the tested hardware and meets documented SLOs; accepted operations remain correct
under load; expected conflicts are separated from failures; clean database restore and
service restart are demonstrated.

**Tests required:** Sustained and spike load on vote/edit/control plus mixed scenario,
WebSocket connection test, resource-leak soak, dependency outage/recovery, PostgreSQL
backup restore, and clean-host deployment rehearsal.

**Dependencies:** Milestones 6-10.

## Milestone 12 - Mandatory evaluation release

**What gets built:** No new features. Resolve defects, freeze API/schema, verify README
and commands, prepare requirement-to-demo script, record known limits, and tag the
mandatory release only after a clean-clone rehearsal.

**Acceptance criteria:** Every requirement ID in `REQUIREMENTS.md` points to passing
evidence; all three services work from mobile with DemoProvider; CI is green; no secret
or dependency artifact is tracked; each team member can explain architecture,
concurrency, security, and measured capacity.

**Tests required:** Full CI twice from clean state, fresh-machine bootstrap, migration
up/down safety review, Android physical-device demo, multi-client concurrency demo,
credential-free demo, optional Spotify demo, and final PDF-to-ledger reread.

**Dependencies:** Milestones 1-11.

## Milestone 13+ - Bonuses, one at a time

**What gets built:** Responsive web, proximity/IoT, subscription tiers, or offline sync,
each on a separately scoped decision and milestone. Offline sync comes last because it
changes the authoritative-client and conflict model most deeply.

**Acceptance criteria:** Mandatory release remains green and unchanged; the selected
bonus has explicit product behavior, security/privacy analysis, and no regression to
Android or the three services.

**Tests required:** Bonus-specific unit/integration/e2e plus the complete mandatory
regression suite.

**Dependencies:** Milestone 12 mandatory release. Never begin merely to collect partial
bonus credit; the subject evaluates no bonus unless mandatory work is perfect.
