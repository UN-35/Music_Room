# Evaluation evidence map

Every mandatory requirement ID from [`REQUIREMENTS.md`](REQUIREMENTS.md) mapped to the
automated test that proves it and the step that shows it live during the defense.
Test files are under `apps/api/test/integration/` (PostgreSQL + Socket.IO, run by
`npm run test:integration`), `apps/api/src/**/*.spec.ts` (unit), `apps/mobile/test/`
(widget), and `apps/mobile/integration_test/` (Android). The live steps follow
[`DEMO_GUIDE.md`](DEMO_GUIDE.md); "Alice" and "Bob" are the two prepared accounts.

To show any log row live:
`SELECT created_at, action, outcome, platform, device, app_version, metadata FROM audit_logs ORDER BY created_at DESC LIMIT 20;`

## Users, authentication, and profiles (V.1)

| ID | Automated evidence | Live demonstration |
|---|---|---|
| USR-01 | `auth` › *enforces verification, single-use tokens, sessions, logout, and reset* | First launch shows Welcome with Create account / Sign in. |
| USR-02 | `auth` › same, plus *creates Google accounts by subject…* | Register with email/password; Google button when configured. |
| USR-03 | `auth` › *requires explicit Google linking and enforces subject ownership* | Profile drawer → Profile → Link Google (asks for the current password). |
| USR-04–06 | `auth` › *enforces profile privacy, friendship transitions, blocking, and taste discovery* | Profile drawer → Friends → edit public / friends / private sections; view Bob's profile as friend and as stranger. |
| USR-07 | same test; `serializes friendship and preference mutations…` | Profile drawer → Friends → add a genre/artist/track preference. |
| USR-08 | `auth` › *enforces verification…*, *invalidates older verification tokens…* | Register → the app blocks collaboration until the emailed token is entered (Mailpit). |
| USR-09 | `auth` › *enforces verification… and reset* (non-enumerating, single-use) | Sign in → Forgot password → token from Mailpit → new password; old sessions are revoked. |

## Music Track Vote (V.2.1)

| ID | Automated evidence | Live demonstration |
|---|---|---|
| VOTE-01/02 | `vote-events` › *converges concurrent same-track suggestions…*, *counts 50 distinct… voters exactly once* | Suggest a track, vote from Alice and Bob; it moves up the queue. |
| VOTE-03/06 | `vote-policy` › *defaults to a public event that everyone can find and vote in* (API and DB column defaults) | Create an event without changing options: Public / Everyone. |
| VOTE-04 | same | Bob finds Alice's public event in discovery and votes. |
| VOTE-05 | `vote-policy` › *conceals a private event…*; `vote-events` › *does not expose a private invited event after host blocks…* | Make it private: hidden from a third account until invited. |
| VOTE-07 | `vote-policy` › *restricts voting to invited users while a public event stays visible* | Invited-only event: visible to all, vote refused for non-invitees. |
| VOTE-08 | `vote-policy` › *accepts votes only inside the radius, during the window, with a fresh and accurate fix*; *uses server time…* | Location & time event: the app asks for location only when voting; outside the radius or window the vote is refused. |
| VOTE-09 | `vote-events` › 13 barrier-controlled race tests (*does not lose votes…*, *orders vote-before-advance…*, …); `load/capacity-mixed.js` | Two phones vote at once; both counted. |

## Music Control Delegation (V.2.2)

| ID | Automated evidence | Live demonstration |
|---|---|---|
| CTRL-01 | `control` › *enforces the complete owner, friendship, device, permission…matrix* | Devices → Alice's device; Control → grant is per device. |
| CTRL-02 | same; `control.socket` › *delivers… only to the owner and exact authorized grantee* | Grant Bob control of one device with chosen permissions. |
| CTRL-03 | `control` › *serializes revoke versus command…*, *executes one device in sequence…*, *recovers an expired lease…* | Bob pauses/resumes Alice's device; Alice revokes; Bob's next command is refused immediately. |

## Music Playlist Editor (V.2.3)

| ID | Automated evidence | Live demonstration |
|---|---|---|
| PLE-01 | `vote-events.socket` › *converges two independent playlist clients through a reconnect revision gap…* | Alice and Bob edit the same playlist; changes appear live. |
| PLE-02 | `playlists` › *ranks public discovery by deterministic provider-neutral preference overlap* | Discover shows playlists from people with the same tastes. |
| PLE-03/04/06 | `playlists` › *allows public everyone edits…* | Default new playlist: Public / Everyone can edit. |
| PLE-05 | `playlists` › *applies public/private visibility, invitation editing, blocks, and default-deny* | Private playlist hidden from strangers until invited. |
| PLE-07 | `playlists` › *applies invited-only editing on public playlists…* | Invited-only: readable by all, editable only by invitees. |
| PLE-08 | `playlists` › *serializes simultaneous same-item and different-item moves…*, *returns exact prior results for retries…* | Move the same track on both phones at once: one commits, the other gets an explicit conflict and resyncs. |

## Backend, API, and mobile (V.3–V.5)

| ID | Automated evidence | Live demonstration |
|---|---|---|
| SRV-01/02 | All integration suites run against PostgreSQL; clients refetch REST state after events | Kill and relaunch the app: everything comes back from the server. |
| API-01–04 | `npm run openapi:check` (contract drift fails CI) | Open Swagger at `/docs`; ADRs in `DECISIONS.md` justify REST/JSON. |
| MOB-01 | `integration_test/live_mobile_e2e_test.dart` A–E on Android; 94 widget tests | The whole demo uses only the app. |
| MOB-03 | Mobile tests assert no local-only mutation; conflicts resync from REST | Edits stay provisional until the server confirms. |
| MOB-04 | `live_mobile_e2e_test.dart` › *E: backend switching…*; `api_config_test.dart` | Profile drawer → Profile → Backend settings → change URL (health-checked first). |
| MOB-05 | `auth` › Google verifier boundary tests | Google sign-in when client IDs are configured. |

## Security, logging, load, and quality (V.6–V.8)

| ID | Automated evidence | Live demonstration |
|---|---|---|
| SEC-01 | Privacy/authorization matrices in `auth`, `playlists`, `vote-policy`, `control` | Bob cannot read Alice's private profile or private playlist (404). |
| SEC-02/03 | `security-boundary` (CORS, headers, malformed input, JWT errors), `auth` › *rate limits abuse…*, *serializes simultaneous refresh and revokes the family on replay* | Six wrong passwords → rate limited. Sessions & devices → revoke the other phone; it is signed out instantly. |
| SEC-04 | [`THREAT_MODEL.md`](THREAT_MODEL.md), [`SECURITY_REVIEW.md`](SECURITY_REVIEW.md) | Discuss residual risks (GPS spoofing, provider outage). |
| SEC-05 | CI gitleaks scan + `scripts/check-repository.sh`; `.env` ignored | `git ls-files | grep .env` shows only `.env.example`. |
| LOG-01 | `telemetry` › all four tests; `read-audit.interceptor.spec.ts`; `telemetry_reporter_test.dart` | Navigate in the app, then run the SQL above: screen views, reads, and actions appear. |
| LOG-02 | same (platform, device, app version asserted on every row) | Same query: `platform`, `device`, `app_version` columns. |
| LOAD-01–04 | [`CAPACITY.md`](CAPACITY.md): `load/capacity-mixed.js` with step, sustained, and spike profiles on named hardware | `make host-info`; walk through the capacity table and the SLO. |
| QA-01/02 | CI: backend unit + integration, mobile widget/golden, Android emulator, k6 smokes | Show the green GitHub Actions run. |
| SUB-01 | Clean-clone rehearsal in [`RELEASE_CHECKLIST.md`](RELEASE_CHECKLIST.md) | `git clone` → `make setup` → `make infra-up` → `make backend-dev`. |
