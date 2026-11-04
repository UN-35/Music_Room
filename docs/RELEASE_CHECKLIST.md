# Remaining mandatory release work

This checklist tracks the open gates in `ROADMAP.md`. Local validation does not close
a milestone that requires clean-clone CI or physical-device evidence. Record the
commit, environment, command, result, and artifact location for each completed gate.
Keep credentials, tokens, device serials, and private payloads out of evidence.

## Milestone 10 — Complete mobile experience

- [ ] Run the full Flutter format, analysis, widget/golden, and accessibility checks
  with the pinned CI toolchain; investigate failures rather than regenerating images
  solely to obtain a pass.
- [x] Fixture and real-stack Android integration evidence: 6/6 twice on a local
  Android 16 arm64 emulator, commit `a0c2fe6` (login, all three services, backend
  switching, exact-session revocation). See `MOBILE_VALIDATION.md`.
- [ ] Same suites green in the hosted `android-live-integration` job on the final commit.
- [ ] Run the physical Android smoke in `DEMO_GUIDE.md`: install/launch, login,
  navigation, Track Vote, Playlist, Control, Community/Music, Sessions, connectivity,
  just-in-time location permission, and sign-out. Record model, Android/app versions,
  endpoint type, and per-flow PASS/FAIL.
- [ ] Fix observed defects, rerun affected checks, and update the UX evidence and
  roadmap only when all M10 gates pass.

The iPhone Safari preview is useful additional testing. It does not satisfy the
physical Android gate. The installed Mac linker cannot read the MacOSX27.0 SDK's
`arm64e.x1` architecture. A temporary `xcrun` selector using the installed MacOSX15.4
SDK allows native tests to execute; setting `SDKROOT` alone did not work because the
native dependency explicitly queries `xcrun --show-sdk-path --sdk macosx`.
With pinned Flutter 3.47.2 and the session recovery/isolation fixes, 91 tests pass and nine golden
comparisons fail on this Mac. The pixel differences are identical to the 3.47.8 run
(0.19–1.85% per image), so switching Flutter versions did not resolve them. The patch
also passes transport/realtime, authentication-race, and live-configuration regression
tests and analysis/format checks.
Verify the goldens in the pinned Linux CI environment; do not overwrite those baselines
to hide local rendering differences. These local results do not close the hosted gate.
An isolated Ubuntu 24.04 ARM64 check now passes 99 tests and eight of nine screenshot
comparisons; Home retains a 588-pixel difference. See `MOBILE_VALIDATION.md` for the
source snapshot and the diagnosed hosted emulator disk-space failure. The new AVD disk
budget still requires a hosted rerun.

## Milestone 11 — Capacity, resilience, and operations

Completed 2026-11-03 on commit `fc1c220`; evidence in [`CAPACITY.md`](CAPACITY.md) and
[`OPERATIONS.md`](OPERATIONS.md).

- [x] Step, sustained, and spike k6 workloads over all three services with expected
  conflicts separated from failures (`load/capacity-mixed.js`).
- [x] WebSocket connections held under load; sustained run showed no memory growth.
- [x] Latency, errors, throughput, CPU/RAM measured; 1,600 simultaneous users on named
  hardware within the SLO.
- [x] Redis and PostgreSQL outage/recovery drill passes (`make resilience-check`).
- [x] PostgreSQL backup restored into an isolated database and verified
  (`make backup-restore-check`).
- [x] Operations runbook: deploy, monitoring, backup/restore, recovery.
- [ ] Optional: a 45-minute soak (`PROFILE=soak`) and a multi-process API run on a
  dedicated server.

## Milestone 12 — Mandatory evaluation release

- [ ] Resolve remaining defects and review API/schema migration safety.
- [x] Fresh-clone rehearsal (2026-11-04, commit `53a1896`): `git clone` → `make setup`
  (private `.env`, locked installs, tree unchanged) → `make backend-check` (51 tests,
  lint, typecheck, build, OpenAPI drift) → 12 migrations on an empty database → API
  ready with Swagger. Docker Compose was not available on that host; CI covers it.
- [ ] Run full CI twice from clean state.
- [ ] Check dependency and secret gates; review remaining moderate advisories.
- [ ] Map every mandatory requirement in `REQUIREMENTS.md` to passing evidence and a
  concrete evaluator demo step; reread against the supplied subject PDF.
- [ ] Demonstrate physical Android, multiple concurrent clients, and the
  credential-free DemoProvider flow; document known limitations.
- [ ] Verify README commands and the deployment/demo runbooks, freeze API/schema,
  and tag the release after all required evidence passes.

Bonus work starts only after the mandatory release gate. Google/Spotify credentials
must never be required for the mandatory evaluation path.
