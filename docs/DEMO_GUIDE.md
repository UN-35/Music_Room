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
2. **Track Vote:** open the prepared public event, search the canonical demo catalog,
   suggest a track, and vote. Sign in as the collaborator on a second client to observe
   committed updates and reconnect/resync behavior. Location is requested only if a
   location-constrained event action is chosen.
3. **Playlists:** open `Evaluator Playlist` from either account. Make an edit on one
   client, observe the revision update on the other, then briefly disconnect one client
   and verify that reconnect performs an authoritative resync. A stale edit remains an
   explicit conflict; it is never silently overwritten.
4. **Control:** the owner can review and update the prepared grant for the demo playback
   device. The collaborator sees the shared device and can issue the granted
   play/pause/resume/stop/next commands. Both clients converge on the provider-neutral
   playback state and command history.
5. **Community / Music / Account:** review the accepted friendship, DemoProvider
   connection and devices, Sessions & devices, and the backend switcher. Changing the
   backend requires a successful health check, signs out the old environment, and
   disposes its live clients before new REST/realtime clients are composed.

## Android integration harness

The Pass A harness covers Track Vote, playlist collaboration, control, session
invalidation, and backend switching with deterministic fixtures:

```sh
cd apps/mobile
flutter test integration_test/mobile_experience_test.dart -d <android-device-id>
```

Running this harness on physical Android hardware, the physical-device walkthrough,
and the final accessibility/golden review remain the Milestone 10 Pass B evidence gate.
