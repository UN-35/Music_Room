# Mobile UX audit

Audited 2026-10-11 against the Flutter client at the start of Milestone 10 Pass A.
This is an implementation inventory, not a visual mock-up. The findings below drive
the Pass A work and preserve the existing M1-M9 domain and authorization behavior.

## Cross-cutting findings

- Authenticated users currently land on Account and reach the three assessed services
  through a long button column. There is no durable information architecture or tab
  state preservation.
- Feature APIs and metadata providers are constructed in several screen callbacks.
  They share `AuthController`, but composition is duplicated and makes backend-switch
  correctness harder to demonstrate.
- Loading, empty, error, offline, access-loss, and realtime states use unrelated
  spinners, raw exception text, inline text, and snackbars. Connectivity failures are
  not presented consistently.
- Most pages scroll on small screens, but dialog forms and dense action rows can clip
  with enlarged text. Several icon-only actions have tooltips but incomplete semantics.
- Material 3 is enabled, but colors, spacing, cards, status indicators, and destructive
  actions are not centralized.

## Screen inventory

### Welcome

- **Purpose/entry:** signed-out root; routes to registration, login, Google auth, and
  backend settings.
- **Main actions:** register, sign in, Google sign in/register, choose backend.
- **States:** auth feedback and busy-disabled buttons exist; no useful offline banner;
  backend failure is shown as auth feedback.
- **Accessibility/sizing/navigation:** scroll-constrained form wrapper is good, settings
  icon has a tooltip, but visual identity and evaluator guidance are minimal.

### Registration and login

- **Purpose/entry:** modal routes from Welcome; create or restore an account.
- **Main actions:** email/password submit, password-reset entry, Google alternatives.
- **States:** inline validation and busy prevention exist; API messages are centralized
  through `AuthController`; transient network failure needs clearer wording.
- **Accessibility/sizing/navigation:** labelled fields and scrolling exist; focus order
  follows layout. Enlarged-text and narrow-screen regression coverage is missing.

### Email verification

- **Purpose/entry:** auth state after registration or unverified login.
- **Main actions:** enter token, resend, cancel.
- **States:** busy/error feedback exists; no offline guidance; token handling remains
  intentionally manual for Mailpit/evaluation.
- **Accessibility/sizing/navigation:** labelled input and scrolling are present; action
  hierarchy needs the shared visual system.

### Password reset

- **Purpose/entry:** login recovery route.
- **Main actions:** request reset, submit token and new password.
- **States:** controller feedback and disabled-busy behavior exist; network/auth failures
  need distinct presentation.
- **Accessibility/sizing/navigation:** labelled fields and validation exist; short-screen
  and enlarged-text tests are missing.

### Authenticated landing / Account

- **Purpose/entry:** current authenticated root; currently combines identity, Google,
  all product launchers, sessions, backend settings, and logout.
- **Main actions:** every major application workflow.
- **States:** almost no remote loading state; feature construction is embedded in button
  callbacks; long vertical navigation obscures Track Vote, Playlists, and Control.
- **Accessibility/sizing/navigation:** scrollable but cognitively dense. Replace with a
  four-destination shell while retaining one `AuthController`.

### Sessions & devices

- **Purpose/entry:** Account; inspect and revoke authentication sessions.
- **Main actions:** refresh, revoke one, revoke all others, logout current device.
- **States:** safe loading/error copy and confirmations exist; empty state and offline
  recovery should use shared components. Authentication invalidation correctly exits.
- **Accessibility/sizing/navigation:** cards adapt reasonably; status uses text as well
  as color. Confirm dialogs need enlarged-text coverage.

### Community: profile, preferences, friends

- **Purpose/entry:** Account launcher; profile editing, discovery, friendships, blocks,
  and music taste.
- **Main actions:** edit profile, add/remove preferences, search/request/accept/remove,
  block/unblock.
- **States:** one bulk load and refresh exist, but failures expose `toString()`; partial
  empty states are plain text; no offline/action-disabled pattern.
- **Accessibility/sizing/navigation:** long scroll is usable, but dense dialogs/actions
  and block confirmation need consistency. This becomes the Community tab.

### Music: provider connection, catalog, playback devices

- **Purpose/entry:** Account launcher; connect DemoProvider, sync devices, search tracks,
  and issue owner playback actions.
- **Main actions:** connect/sync, disconnect, select device, search, play/pause/resume.
- **States:** full-screen spinner and raw exceptions; no dedicated disconnected,
  authorization-expired, unavailable, rate-limited, device-unavailable, or unsupported
  presentation. Empty device/catalog states are weak.
- **Accessibility/sizing/navigation:** icon controls have tooltips; the radio row can be
  crowded on narrow screens. This becomes the Music tab.

### Track Vote

- **Purpose/entry:** Account launcher; create/discover events, invite, suggest, vote,
  advance, and retry provider playback.
- **Main actions:** event policy/visibility/device configuration and collaborative queue.
- **States:** initial spinner only disables create; raw errors and provider codes leak;
  reconnect/resync has no unified visual state; access loss is not differentiated.
- **Location:** permission is invoked only for constrained actions, but the OS prompt has
  no rationale. Denied, permanently denied, and disabled-services states are collapsed
  into exceptions.
- **Accessibility/sizing/navigation:** scrollable, but icon-only suggest/vote/invitation
  actions need explicit semantics/tooltips and dense forms need narrow-screen tests.

### Playlists

- **Purpose/entry:** Account launcher; mine/discover, create, invite, and revisioned
  collaborative editing.
- **Main actions:** create/update/delete, open, catalog search, add/remove/move, invite.
- **States:** responsive list/editor split exists. Initial retry exists, but raw failure
  text is used. A 409 refreshes authoritative state and records a conflict message, yet
  the UI does not clearly say the attempted edit was not applied or offer a deliberate
  retry. Access removal returns to the list without a shared access-loss state.
- **Accessibility/sizing/navigation:** wide layout is useful; action icon tooltips and
  semantics are incomplete; delete confirmation already exists.

### Control / Device Sharing

- **Purpose/entry:** Account launcher; owner grants and grantee commands/history.
- **Main actions:** select device, grant/update/revoke, play/stop/pause/resume/next,
  retry indeterminate transport, inspect command state.
- **States:** loading/error/empty and access-change handling are stronger than other
  features, but presentation is local to this screen. Realtime status is not unified;
  provider-neutral failures need consistent human-readable treatment.
- **Accessibility/sizing/navigation:** scrollable and labelled, but dense control wraps
  and dialogs require enlarged-text/narrow-viewport evidence. Revoke is confirmed.

### Backend settings

- **Purpose/entry:** Welcome and Account; select the API environment.
- **Main actions:** validate URL, health-check, apply.
- **States:** current backend is visible and candidate health can be checked; raw health
  exception text is displayed. Applying does not require a successful health check or
  explicitly confirm sign-out. Backend selection is runtime-only by current design.
- **Correctness/navigation:** features opened after a switch use the new `AuthController`
  URL, but duplicated service construction obscures REST/realtime convergence evidence.

## Pass A implementation priorities

1. Introduce a four-destination authenticated shell and one scoped service composition.
2. Centralize Material 3 tokens and async/offline/realtime/access-loss components.
3. Make the three assessed services prominent on Home and retain feature state through
   nested navigation.
4. Add honest connectivity handling, provider-neutral messages, playlist conflict
   recovery, and just-in-time location rationale/decision states.
5. Harden backend switching and add accessibility, viewport, widget/golden, and real
   `integration_test` foundations without claiming physical-device execution.

## Pass B final review

Reviewed 2026-10-11 after Pass A implementation.

### Information architecture and state handling

- The authenticated root is now a state-preserving Home / Community / Music / Account
  shell with one `AuthController` and one scoped service composition. The mandatory
  Track Vote, Playlist, and Control flows are prominent on Home.
- Shared loading, empty, safe-error, offline/retry, reconnecting, resyncing, access-lost,
  and conflict components replace blank bodies and raw exception strings. A transient
  network failure preserves authentication; stable session invalidation clears it.
- Playlist conflicts explain that another listener changed the playlist, refetch the
  authoritative revision, and offer an explicit retry. Provider failures use the
  provider-neutral vocabulary. `worker_lease_expired` now tells the listener that the
  command outcome could not be confirmed and asks them to refresh, without exposing
  queue-worker or lease implementation details.

### Reviewed deterministic baselines

The committed goldens were generated from fixed data and reviewed rather than accepted
as a bulk unexplained update:

- `welcome_login.png`, `home.png`, `community.png`, `music_devices.png`;
- `track_vote.png`, `playlist_editor.png`, `control_activity.png`, `sessions.png`;
- `common_remote_states.png` for empty, error, offline, retry, and reconnect states.

The baselines contain no clocks, random identifiers, network responses, or credentials.
The fixture test data uses fixed dates and names. Functional widget assertions remain
alongside the visual comparisons so a visually similar but behaviorally broken screen
does not pass.

### Accessibility and responsive inspection

- Automated widget runs cover 320x640, 360x800 at 1.8x text, 412x915, and 1280x900.
  Representative controls were also checked with Flutter's Android touch-target,
  labelled-target, and contrast guidelines.
- The reviewed goldens show scrollable phone layouts with no RenderFlex overflow or
  clipped critical action. Forms have persistent labels; icon-only actions expose
  tooltips; status chips and banners use text/icons as well as color; action targets use
  Material controls sized to the platform minimum.
- Dialog content for backend switching, grants, playlists, sessions, and location
  rationale is scrollable, so enlarged text does not hide the confirmation actions.
  Focus order follows visual order and text fields retain standard keyboard traversal.

### Location permission review

- No location API runs during startup, login, or Home; widget evidence asserts zero
  requests before a location-constrained Track Vote action and before the rationale is
  accepted.
- Denied remains nonfatal, permanently denied offers system settings, disabled services
  has distinct guidance, and granted data is obtained from the platform provider rather
  than fabricated. Hosted emulator setup records the installed permission state; it is
  not claimed as physical GPS evidence.

### Evidence classification and open gate

- `mobile_experience_test.dart`: deterministic Android UI/platform fixture harness.
- `live_mobile_e2e_test.dart`: real-stack Android E2E using the production composition,
  real API/database/cache/sessions/DemoProvider, and first-party realtime clients.
- Physical-device smoke: separate manual evidence; no authorized phone was attached to
  this environment (`flutter devices` listed only Linux and `adb devices -l` was empty).

M10 remains Pass B in progress until the physical Android checklist in `DEMO_GUIDE.md`
passes. No emulator or widget result is substituted for that evidence.

## Session recovery follow-up — 2026-10-25

Authenticated HTTP and realtime refresh previously invalidated the session for every
refresh exception, including transport outages, rate limits, and temporary server
failures. They now preserve credentials for those failures and allow a later request
or reconnect to refresh again. A refresh rejected with HTTP 401 still invalidates the
session, and explicit socket revocation still permanently stops reconnecting.

Regression coverage checks recovery after transport/429/503 failures, rejected refresh
and token reuse, and revocation while a socket refresh is in flight. This follow-up
concerns an already authenticated session; it does not claim offline startup support
or replace the required Android device evidence.

### Authentication transition race coverage

Refresh results are now bound to the session that started them. Sign-out, revocation,
and backend changes invalidate pending results before they can publish credentials.
Secure session writes/clears are serialized, and a delayed clear cannot erase a newer
successful login. Stale refresh rejections are classified as `SESSION_CHANGED` rather
than HTTP 401 so transports do not invalidate the replacement session.

Regression tests cover all three transitions, a revocation during an in-flight storage
write, failed reauthentication during revocation, and delayed logout after a new login.
Pinned Flutter 3.47.2 on this Mac now reports 80 passing tests and the same nine failing
golden comparisons; analysis passes. No screenshot baseline was regenerated.

The required live Android job and Make target now reject incomplete configuration
instead of silently skipping. Local configuration tests cover optional skipping,
required execution, and secret-free missing-key diagnostics. Hosted golden failures
are retained as comparison-image artifacts for review.

### Feature client isolation after session changes

The authenticated feature composition now captures its backend and session version.
All six HTTP adapters validate that scope before reading credentials, after metadata
setup, after responses, and around refresh/retry. A disposed or replaced composition
cannot send another request or create a realtime client. Old realtime callbacks cannot
refresh or invalidate the replacement session, and their token reader never returns
credentials from a new login.

Tests exercise delayed metadata, successful responses and 401s from an old session,
refresh completion/rejection, a delayed retry rejection, anonymous token isolation,
and reuse of all six adapters after backend switch, new login, or disposal. The pinned
local suite now has 91 passing tests and the same nine golden comparison failures.
No visual baseline was changed.
