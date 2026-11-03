# Remaining mandatory release work

This checklist tracks the open gates in `ROADMAP.md`. Local validation does not close
a milestone that requires clean-clone CI or physical-device evidence. Record the
commit, environment, command, result, and artifact location for each completed gate.
Keep credentials, tokens, device serials, and private payloads out of evidence.

## Milestone 10 — Complete mobile experience

- [ ] Run the full Flutter format, analysis, widget/golden, and accessibility checks
  with the pinned CI toolchain; investigate failures rather than regenerating images
  solely to obtain a pass.
- [ ] Obtain passing hosted fixture and real-stack Android integration evidence for
  the final commit, including login, all three collaboration services, backend
  switching, and exact-session revocation.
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

- [ ] Run sustained, spike, and mixed k6 workloads for voting, playlist edits, and
  delegated control; distinguish expected conflicts from unexpected failures.
- [ ] Exercise WebSocket connection load and a resource-leak soak.
- [ ] Measure latency, errors, throughput, and host resources; publish a capacity
  report naming the tested hardware, configuration, workload, and supported load.
- [ ] Exercise PostgreSQL, Redis, and provider outage/recovery with correctness and
  readiness checks.
- [ ] Restore a PostgreSQL backup into an isolated database and verify data and API
  behavior after restart.
- [ ] Document metrics, alert interpretation, backup/restore, deployment, and recovery
  commands; rehearse deployment on a clean host.

Existing short k6 correctness smokes are a foundation, not a capacity measurement.

## Milestone 12 — Mandatory evaluation release

- [ ] Resolve remaining defects and review API/schema migration safety.
- [ ] Run full CI twice from clean state and rehearse fresh-machine setup.
- [ ] Check dependency and secret gates; review remaining moderate advisories.
- [ ] Map every mandatory requirement in `REQUIREMENTS.md` to passing evidence and a
  concrete evaluator demo step; reread against the supplied subject PDF.
- [ ] Demonstrate physical Android, multiple concurrent clients, and the
  credential-free DemoProvider flow; document known limitations.
- [ ] Verify README commands and the deployment/demo runbooks, freeze API/schema,
  and tag the release after all required evidence passes.

Bonus work starts only after the mandatory release gate. Google/Spotify credentials
must never be required for the mandatory evaluation path.
