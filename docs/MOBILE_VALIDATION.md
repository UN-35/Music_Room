# Mobile validation environments

## Reference widget and screenshot checks

Use Linux and Flutter 3.47.2 for the committed screenshot baselines:

```sh
make mobile-linux-check
# Or select an existing SDK explicitly:
make mobile-linux-check FLUTTER=/path/to/flutter/bin/flutter
```

`scripts/check-mobile-linux.sh` rejects a different OS or Flutter version, restores
the locked packages with `--enforce-lockfile`, checks formatting without rewriting
source, runs analysis, and executes every test under `apps/mobile/test`. It does not
update screenshot baselines or relax pixel comparisons. The widget suite uses fixtures
and does not require the API, PostgreSQL, Redis, or provider credentials.

CI runs this same script on the pinned `ubuntu-24.04` runner with Flutter 3.47.2. On a
failure, download `mobile-golden-failures` to inspect the expected, actual, and diff
images. Review the result before changing any committed screenshot.

## Native development checks

```sh
make mobile-check
```

Native checks remain useful on macOS, but their screenshot results are not substituted
for the Linux reference run. The current Mac has nine pixel-comparison failures with
both Flutter 3.47.2 and 3.47.8; the baselines have been preserved. Its installed linker
also cannot read the newest Apple SDK, so native tests need a compatible Apple
toolchain. Linux validation avoids that host toolchain dependency.

## Android and physical-device gates

The Linux widget/screenshot command does not execute the fixture or real-stack Android
integration suites. Follow `DEMO_GUIDE.md` for those suites and the separate physical
Android smoke. Required live integration runs fail if their backend/account/resource
defines are missing; a skipped local live test is not passing release evidence.

Milestone 10 remains open until the final source has hosted Android integration and
physical-device evidence. A local Linux run is additional evidence, not a clean-clone
CI claim.

## Local Ubuntu ARM64 run

On 2026-10-27, an isolated Ubuntu 24.04 ARM64 VM ran the shared check with Flutter
3.47.2 / Dart 3.13.2. Formatting and analysis passed. The suite reported 99 passing
tests and one failure: `authenticated Home visual baseline`, with 588 differing pixels
(0.02%). The other eight committed screenshots matched exactly. The remaining Home
comparison needs verification on the x86_64 reference runner; its baseline and the
comparison threshold remain unchanged.

The tested source snapshot includes tracked files and unignored new source files,
excluding local/generated outputs such as `GeneratedPluginRegistrant.java`. Its
SHA-256 manifest is `1baa06c7b0911eb89596a12457c8671049f9775ef598d4f1dc1f4d00d246d4b0`.
This snapshot contains local changes on top of `27df9a3d3a3265e8f6cce137d06498c527ab5bd8`;
it is not represented as a clean-clone or hosted run.

## Local Android emulator run

On 2026-11-04, `integration_test/ci_android_test.dart` (the same entrypoint CI uses)
ran on a local Android 16 (API 36, arm64-v8a) Pixel 6 emulator with
`LIVE_E2E_REQUIRED=true`, against the real API, PostgreSQL 17.11, Redis 7.4.9,
DemoProvider, and Socket.IO. Result: **6/6 passed, twice** (fixture tests A–E and the
real-backend evaluator journey), commit `a0c2fe6`.

Getting there found three problems, all fixed in that commit:

- **App bug:** when a session ended (server revocation, rejected refresh, or sign-out
  from Sessions & devices) the app signed out, but a pushed feature screen stayed on
  top of the sign-in screen. The app now closes pushed screens on sign-out.
- **Double pop:** Backend settings popped itself after the backend switch had already
  closed it, removing the root route. It now pops only while it is current.
- **Test isolation:** the journey tapped the first "Evaluator Track Vote" in the list,
  which on a shared backend may be another run's event. It now targets its own event and
  playlist by ID.

The server log confirmed the revocation reached exactly one socket. The Android app's
screen views and lifecycle events appear in `audit_logs` with `platform = android`.

## Hosted Android boot failure

[CI run 39278840417](https://github.com/UN-35/Music_Room/actions/runs/39278840417)
passed the Flutter Android/Web job for the baseline commit, but the separate Android
live integration job failed before tests started. The emulator reported 4,499.48 MB
available against 7,372.80 MB needed for its default userdata partition, then the action
waited for an emulator that had already exited.

The workflow now explicitly sets the test AVD data partition to `2048M` and checks for
at least 3 GiB of free space after image installation/AVD creation and before launch.
It fails immediately with a disk diagnostic if that budget is unavailable. A new
hosted run is required to validate emulator boot and the actual Android suites; the
configuration fix is not claimed as a passing device result.
