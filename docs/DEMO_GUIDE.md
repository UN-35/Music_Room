# Music Room evaluator demo

This flow uses only the local Music Room stack, Mailpit, and the deterministic
DemoProvider. It requires no Spotify, Google, or paid-service credentials and creates
no production backdoor.

## Prepare the local demo

1. Start PostgreSQL, Redis, Mailpit, and the API, then apply migrations:

   ```sh
   make infra-up
   make migration-run
   make backend-dev
   ```

2. In another terminal, create two verified users, an accepted friendship, a
   DemoProvider connection/device, canonical track data, and prepared collaboration
   resources through the same public APIs used by the app:

   ```sh
   node scripts/setup-mobile-demo.mjs
   cat /tmp/music-room-mobile-demo.json
   ```

   The generated credential file is outside the repository with mode `0600`. Every run
   creates fresh accounts and resources, so it is deterministic in shape without
   depending on old database state. Delete it after evaluation.

3. Start the Android app with `make mobile-run`, or Flutter Web with the API URL
   configured for the browser host. Sign in as the generated owner account.

## Chronological evaluator flow

1. **Home:** confirm the three prominent cards—Track Vote, Playlists, and Control—and
   the backend/DemoProvider readiness summary.
2. **Events:** open the prepared public event, search the canonical demo catalog,
   suggest a track, and vote. Sign in as the collaborator on a second client to observe
   committed updates and reconnect/resync behavior. Location is requested only if a
   location-constrained event action is chosen.
3. **Playlists:** open `Evaluator Playlist` from either account. Make an edit on one
   client, observe the revision update on the other, then briefly disconnect one client
   and verify that reconnect performs an authoritative resync. A stale edit remains an
   explicit conflict; it is never silently overwritten.
4. **Devices:** the owner can review and update the prepared grant for the demo playback
   device. The collaborator sees the shared device and can issue the granted
   play/pause/resume/stop/next commands. Both clients converge on the provider-neutral
   playback state and command history.
5. **Profile drawer:** open the avatar menu to review the accepted friendship, then open
   Settings for DemoProvider connections, Sessions & devices, and the backend switcher.
   Changing the backend requires a successful health check, signs out the old
   environment, and disposes its live clients before new REST/realtime clients are
   composed.

## Android evidence layers

The deterministic UI/platform harness covers navigation and integration seams with
controlled fixtures. It is useful, but it is not real-backend evidence:

```sh
cd apps/mobile
flutter test integration_test/mobile_experience_test.dart -d <android-device-id>
```

For the real-stack suite, start the backend stack first. For an emulator, keep the app
URL at `10.0.2.2`; for a phone, use an HTTPS endpoint or an address reachable from that
phone. The setup script creates both its human-readable output and a mode-0600 Flutter
define file outside the repository:

```sh
node scripts/backend-port-alias.mjs &
MOBILE_APP_API_URL=http://10.0.2.2:3000 \
MOBILE_APP_API_B_URL=http://10.0.2.2:3001 \
  make mobile-demo-setup
make mobile-live-integration DEVICE=<android-device-id>
```

`live_mobile_e2e_test.dart` signs in through the UI and uses the production service
composition, real sessions/HTTP/Socket.IO, PostgreSQL, Redis, and DemoProvider. It proves
Track Vote persistence, playlist ordering after reload, delegated playback success,
backend switching through the profile drawer, and server-triggered exact-session
invalidation.
The temporary define file contains credentials and must not be committed or uploaded.
The Make target and hosted Android job set `LIVE_E2E_REQUIRED=true`; missing or blank
backend/account/resource defines fail the run instead of silently skipping the real
journey. Diagnostics name only missing keys. Direct local Flutter invocations without
that flag may still skip when no live configuration is supplied.

On a hosted mobile screenshot failure, inspect the `mobile-golden-failures` artifact
for master, actual, and difference images before changing any baseline.

## Physical Android smoke

After connecting and authorizing a phone, first distinguish it from emulators:

```sh
flutter devices
adb devices -l
```

Then run the app against a backend reachable by the phone and follow the chronological
flow above:

```sh
flutter run -d <physical-device-id> \
  --dart-define=API_BASE_URL=https://<reachable-backend>
```

Record only device model, Android version, app version, endpoint type, and PASS/FAIL for
install/launch, login, Home/navigation, Events, Playlists, Devices, Friends, Sessions,
connectivity, just-in-time location permission, and sign-out. Never record the
device serial. This manual phone result remains required before M10 can be complete.
