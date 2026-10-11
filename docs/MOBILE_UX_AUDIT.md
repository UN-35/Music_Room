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
