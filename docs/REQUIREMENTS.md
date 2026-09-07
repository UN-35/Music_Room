# Requirements and Traceability

## Source and interpretation policy

This ledger is based on `music_room.pdf`, subject **Music Room, Version 6**, 15
PDF pages, generated 2025-12-22. The local source used for this review has SHA-256:

`3b096491e9ad0a0e0ef00e0eb41e5168e5a94b00beafbae1e2b08e13ba7d3ea3`

Page references below use the subject's printed page number. The PDF cover has no
printed number, so the printed number is one less than the PDF page number.

The words **must** and **will** below identify mandatory evaluation commitments.
Items described by the subject as "should" are treated as required where they
affect an explicit evaluation area. Ambiguities are resolved conservatively and
recorded rather than silently weakened.

## Scope decisions

- All three services will be implemented, although the subject requires at least two.
- Android is the mandatory mobile target. Flutter keeps iOS/web possible, but those
  targets are not allowed to delay mandatory Android quality.
- The backend remains authoritative. The mobile app may cache display data but may
  not make final authorization, ordering, vote, playlist, or playback decisions.
- A credential-free demo music provider is part of the mandatory path. Spotify is an
  optional adapter, not a prerequisite for building, testing, or defending the project.
- Bonuses remain out of scope until every mandatory acceptance test passes.

## Requirement ledger

### Process, architecture, and mobile baseline

| ID | Subject requirement / risk | Planned evidence |
|---|---|---|
| AI-01 | Keep human intellectual leadership and make informed decisions (II, pp. 3-4). | ADRs record alternatives and trade-offs; team reviews and owns every decision. |
| AI-02 | Prioritize team/peer collaboration and stay informed about changing technology (II, pp. 3-4). | Small reviewable milestones, pull-request review, and dated provider research. |
| AI-03 | Be transparent about AI use and be able to explain generated work (II, p. 4). | Commit/PR descriptions identify AI-assisted work; evaluation notes require every member to explain it. |
| OBJ-01 | Build a mobile, connected, collaborative client/server product with storage, API, scaling, security, and third-party SDK integration (III, p. 5). | End-to-end architecture and roadmap cover every layer. |
| OBJ-02 | Implement Music Track Vote, Music Control Delegation, and Music Playlist Editor (III, p. 5). | Three independently tested backend modules and complete mobile workflows. |
| OBJ-03 | An external SDK must not do the project's work (warning, III, p. 5). | Domain logic, policy, concurrency, and state live in our backend; providers only search/export/control music. |
| GEN-01 | Backend language and strategy are free choices, but decisions must be justified (IV.1, p. 6). | `ARCHITECTURE.md` and `DECISIONS.md`. |
| GEN-02 | Do not commit third-party libraries (IV.1, p. 6). | Ignore vendor/build directories; CI checks tracked files; only manifests and lockfiles are committed. |
| GEN-03 | Dependencies must download automatically after clone via Makefile or similar (IV.1, p. 6). | Planned `make bootstrap` and Docker Compose workflow restores exact lockfile versions. |
| MOB-01 | The mobile app must perform every necessary project action (IV.2, p. 6). | Android end-to-end tests cover account, profile, friendship, all three services, invitations, licenses, and provider/device setup. |
| MOB-02 | Mobile may be Android or iOS using any technology (IV.2, p. 6). | Flutter app with Android as the mandatory evaluated artifact. |

### Users, authentication, and profiles

| ID | Subject requirement / risk | Planned evidence |
|---|---|---|
| USR-01 | On first use, a user must create an account (V.1, p. 7). | First-run onboarding offers registration; returning users can sign in. |
| USR-02 | Registration must support email/password or Facebook/Google (V.1, p. 7). | Email/password plus Google OpenID Connect. |
| USR-03 | An existing account must be able to link Facebook or Google (V.1, p. 7). | Authenticated, re-confirmed Google linking flow; identity uniqueness enforced. |
| USR-04 | Users must state and update public information (V.1, p. 7). | Public profile fields and update API/UI. |
| USR-05 | Users must state and update friends-only information (V.1, p. 7). | Friends profile section returned only to owner and accepted friends. |
| USR-06 | Users must state and update private information (V.1, p. 7). | Private profile section returned only to its owner. |
| USR-07 | Users must state and update music preferences (V.1, p. 7). | Genre, artist, and track preferences with provider-neutral references. |
| USR-08 | Email/password registration must require email validation (V.1 warning, p. 7). | Unverified accounts have a restricted session and cannot use collaborative services until a single-use verification token succeeds. |
| USR-09 | Email/password users must be invited to change a forgotten password (V.1 warning, p. 7). | Non-enumerating reset request plus expiring, hashed, single-use reset token. |

### Music Track Vote

| ID | Subject requirement / risk | Planned evidence |
|---|---|---|
| SVC-01 | At least two of the three named services must be accessible in the app (V.2, p. 8). | Project decision is all three; mobile/API end-to-end suites prove access. |
| VOTE-01 | Users gathered at an event can suggest the next track (V.2.1, p. 8). | Event queue supports idempotent provider-neutral track proposals. |
| VOTE-02 | Users can vote for the next track; highly voted tracks move earlier (V.2.1, p. 8). | Ranked queue ordered by vote count with deterministic tie-breakers. |
| VOTE-03 | Event visibility defaults to public (V.2.1, p. 8). | Database default and API test. |
| VOTE-04 | Every user can find and vote in a public event (V.2.1, p. 8). | Discovery and authorization policy tests. Voting still respects a stricter configured license. |
| VOTE-05 | Only invited users can find and vote in a private event (V.2.1, p. 8). | Private events are absent from unauthorized search and direct access returns not-found. |
| VOTE-06 | Voting license defaults to everyone (V.2.1, p. 8). | Database default and policy test. |
| VOTE-07 | A license can restrict voting to invited users (V.2.1, p. 8). | `INVITED_ONLY` policy mode and invitation tests. |
| VOTE-08 | A license can restrict voting to a place and time window (V.2.1, p. 8). | `LOCATION_AND_TIME` policy with center, radius, UTC interval, server time, and supplied location. |
| VOTE-09 | Competing votes for the same or different tracks must be handled (V.2.1 warning, p. 8). | Unique vote/proposal constraints, atomic counters, event-row locking for track advance, deterministic order, and parallel integration tests. |

### Music Control Delegation

| ID | Subject requirement / risk | Planned evidence |
|---|---|---|
| CTRL-01 | Music-control licenses must be specific to each device attached to an account (V.2.2, p. 9). | Playback-device registry and grants keyed by device, grantor, grantee, permissions, and expiry. |
| CTRL-02 | A user can delegate music control to different friends (V.2.2, p. 9). | Accepted-friend grants for one or more friends, independently revocable per device. |
| CTRL-03 | Delegated control may not escape its exact license. | Backend checks friendship, device owner, command permission, expiry, revocation, and provider connection on every command. |

### Music Playlist Editor

| ID | Subject requirement / risk | Planned evidence |
|---|---|---|
| PLE-01 | Multiple users collaborate on playlists in real time (V.2.3, p. 9). | REST mutations plus authorized Socket.IO room updates after commit. |
| PLE-02 | Users can collaborate with friends or people with the same tastes to create playlists/radio stations (V.2.3, p. 9). | Invitations and public discovery filtered by music-preference overlap. |
| PLE-03 | Playlist visibility defaults to public (V.2.3, p. 9). | Database default and API test. |
| PLE-04 | Every user can access a public playlist (V.2.3, p. 9). | Read policy tests. Editing still respects a stricter configured license. |
| PLE-05 | Only invited users can access a private playlist (V.2.3, p. 9). | Search exclusion and direct-access not-found policy tests. |
| PLE-06 | Edit license defaults to everyone (V.2.3, p. 9). | Database default and policy test. |
| PLE-07 | A license can restrict editing to invited users (V.2.3, p. 9). | `INVITED_ONLY` edit policy and invitation tests. |
| PLE-08 | Competing moves of the same or different tracks must be handled (V.2.3 warning, p. 9). | Stable item IDs, playlist revision, row lock, idempotency key, explicit `409` conflict/resync, deterministic parallel tests. |

### Backend, API, and mobile behavior

| ID | Subject requirement / risk | Planned evidence |
|---|---|---|
| SRV-01 | All service data must be stored on the backend (V.3, p. 10). | PostgreSQL persistence for users, policy, votes, playlists, grants, commands, and logs. |
| SRV-02 | The backend is the reference and keeper of truth (V.3, p. 10). | Client state is a projection; all mutations are validated and versioned by the backend. |
| API-01 | The API is the backend access point for every application and integration (V.4, p. 10). | Versioned REST API; WebSocket authentication and authorization use the same backend policies. |
| API-02 | API reference documentation must describe methods, inputs, and outputs (V.4, p. 10). | Generated OpenAPI document, Swagger UI, examples, response/error schemas, and CI drift check. |
| API-03 | REST is recommended; the choice and characteristics must be justified (V.4, p. 10). | Resource-oriented `/v1` REST API; ADR explains stateless HTTP semantics and WebSocket boundary. |
| API-04 | JSON is recommended; the choice and characteristics must be justified (V.4, p. 10). | UTF-8 JSON REST payloads; binary media is never proxied by the domain API. |
| MOB-03 | Applications must be remote controls to the backend (V.5, p. 10). | No local-only domain mutation; optimistic UI remains provisional until server confirmation. |
| MOB-04 | Backend address must be configurable in the app for tests (V.5, p. 10). | Build-time default plus debug settings override, validated URL, and reconnect/re-login behavior. |
| MOB-05 | Mobile must implement Facebook or Google authentication (V.5, p. 10). | Google native sign-in hands a token/code to the backend; backend validates issuer, audience, signature, expiry, and `sub`. |

### Security, audit, load, and quality

| ID | Subject requirement / risk | Planned evidence |
|---|---|---|
| SEC-01 | An authenticated user can access their data but not another user's protected data (V.6, p. 11). | Default-deny policy layer and owner/friend/stranger matrix integration tests. |
| SEC-02 | Plan for brute force, session theft, and malicious behavior (V.6, p. 11). | Layered controls in `ARCHITECTURE.md`; threat-focused tests and evaluation checklist. |
| SEC-03 | Implement practical user protections (V.6, p. 11). | Argon2id, short access tokens, rotating hashed refresh tokens, replay revocation, validation, TLS deployment, rate limits, and audit. |
| SEC-04 | Identify remaining hazards and explain practicable protections (V.6, p. 11). | Risk register includes location spoofing, provider outages, OAuth linking, log privacy, and denial of service. |
| LOG-01 | Every mobile action must create a backend log (V.6, p. 11). | API middleware logs server-visible actions; telemetry endpoint records meaningful local user intents and app lifecycle actions. |
| LOG-02 | Logs must include platform, device, and application version (V.6, p. 11). | Required device registration plus validated request metadata on each log. |
| LOAD-01 | Measure and justify API/backend supported load (V.7, p. 11). | Repeatable k6 suite and checked-in result template. |
| LOAD-02 | Measure simultaneous use of all three services (V.7, p. 11). | Vote bursts, playlist-edit conflicts, and delegated-control scenarios with mixed workload. |
| LOAD-03 | State server CPU, RAM, and cloud/on-premise characteristics (V.7, p. 11). | Each result records commit, topology, CPU, RAM, OS, containers, database, dataset, and test duration. |
| LOAD-04 | Claimed maximum users must fit the platform (V.7, p. 11). | Capacity claim is based on measured SLO thresholds, not extrapolated marketing numbers. |
| QA-01 | Work in a team with agility and ability to revisit decisions (V.8, p. 11). | Small milestones, ADR status, issue/PR acceptance criteria, and retrospectives. |
| QA-02 | Set focused tests for every layer (V.8, p. 11). | Domain unit, database integration, API contract/e2e, mobile widget/integration, concurrency, and load suites. |
| SEC-05 | Credentials, API keys, and environment variables must be local `.env` data ignored by Git; public credentials cause failure (V.8 warning, p. 11). | `.env.example` contains names only; `.gitignore`, CI secret scan, pre-commit guidance, and immediate rotation procedure. |
| SUB-01 | Only repository work is evaluated; folder/file names must be checked (VII, p. 14). | Clean-clone rehearsal and release checklist verify the committed tree and documented commands. |

## Bonus ledger - explicitly deferred

| ID | Bonus | Gate and possible implementation |
|---|---|---|
| BON-01 | Responsive web client (VI.1, p. 12). | Only after mandatory gate; evaluate Flutter web against a small dedicated web client. |
| BON-02 | IoT/proximity mechanism such as iBeacon (VI.2, p. 12). | Only after mandatory gate; opt-in beacon discovery with clear mobile permissions. |
| BON-03 | Free and paid offers with feature gating (VI.3, p. 12). | Only after mandatory gate; simulated subscription entitlements unless store billing is explicitly required. |
| BON-04 | Offline mode and synchronization (VI.4, pp. 12-13). | Only after mandatory gate; queued commands, stale-data UX, and explicit merge/conflict policy. |
| BON-GATE | Bonus is assessed only when the mandatory part is complete and works without malfunction (VI warning, p. 13). | Release checklist blocks bonus branches/features until all mandatory acceptance suites are green. |

## Conservative interpretations and evaluation notes

1. **"Any action" logging:** Every semantic application action will be logged: screen
   views/navigation, user commands, API outcomes, authentication events, permission
   decisions, and app lifecycle events. Low-level pointer motion or a tap that maps to
   no application action is not useful audit data. A maintained action-code inventory
   and coverage test make this scope demonstrable rather than subjective.
2. **"License":** The subject uses license as an authorization rule, not necessarily
   a paid entitlement. Domain names use `AccessPolicy` and `ControlGrant`, while the UI
   may retain the word license to match the subject.
3. **Public plus restrictive license:** Visibility controls discovery/read access;
   license controls vote/edit capability. Both policies must allow an action. A private
   resource never becomes discoverable because of a permissive license.
4. **Friends:** Friendship is an accepted, symmetric relationship created from a
   request. Pending, blocked, or removed relationships grant no access.
5. **Location voting:** Mobile coordinates are inherently spoofable. Mandatory scope
   uses OS location, server time, accuracy threshold, radius, freshness, and audit. A
   strong anti-spoof/attestation solution is a residual risk, not falsely claimed.
6. **Music playback:** The subject does not grant music distribution rights. Core
   collaboration uses provider-neutral metadata and a legal demo provider. No external
   catalog audio is copied, rebroadcast, or committed without an explicit compatible
   license.
7. **Social linking:** Matching email addresses never silently links accounts. Linking
   requires an authenticated session and fresh proof from Google to prevent account
   takeover.
8. **Backend truth versus provider truth:** Music Room is authoritative for users,
   policy, collaboration, queue intent, and command history. An external provider is
   authoritative only for its actual playback/device result, which is reconciled back
   into Music Room.

## Mandatory completion gate

Mandatory scope is complete only when all ledger rows have executable evidence, all
three service workflows pass on Android against a clean local deployment, parallel
vote/edit tests are deterministic, the OpenAPI document matches the running API, no
secret is tracked, and the recorded load report covers all three services on named
hardware. A working happy-path demo alone is not sufficient.
