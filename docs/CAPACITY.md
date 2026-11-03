# Capacity and load report

Subject V.7 asks for the supported load of the API and backend, measured with the three
services used simultaneously, and the server characteristics (CPU, RAM, hosting) behind
the claim. This report gives that number, how it was measured, and what limits it.

## Result

**One API process on the host below supports 1,600 simultaneous users using all three
services at once, within the SLO**, measured for 13 minutes sustained and under a 4×
surge, with zero unexpected failures. At that load the API used about 65% of one CPU
core and PostgreSQL about 70% of one core, so the server itself was not saturated. The
test stopped at 1,600 because the load generator shares the same 8 GiB machine; this is
the highest *measured* figure, not an extrapolation.

| Profile (`load/capacity-mixed.js`) | Peak users | Requests | p95 | p99 | Unexpected failures | Realtime joins | Verdict |
|---|---:|---:|---:|---:|---:|---:|:---:|
| Step: +160 users every 2 min | 1,600 | 235,434 (191/s avg, 355/s at peak) | 12 ms | 32 ms | 0.000% | 100% | PASS |
| Sustained: 1,600 for 10 min | 1,600 | 250,982 (352/s at steady state) | 22 ms | 178 ms | 0.000% | 100% | PASS |
| Spike: 400 → 1,600 in 15 s → 400 | 1,600 | 68,292 | 20 ms | 105 ms | 0.000% | 100% | PASS |

Per-service p95 during the sustained run: **Track Vote 35 ms, Playlist Editor 15 ms,
Control Delegation 16 ms**. Realtime delivery lag (commit to Socket.IO emit, measured in
PostgreSQL from `outbox_events`): **p50 18 ms, p95 78 ms**, no backlog afterwards.
14,572 stale playlist moves were correctly answered with `409 PLAYLIST_REVISION_CONFLICT`
and resynchronized; they are expected collaboration behavior, not errors.

### Step profile, per 2-minute window

| Users | Req/s | p95 | p99 | Failures | API CPU (avg / max, % of one core) | API RAM | PostgreSQL CPU |
|---:|---:|---:|---:|---:|---:|---:|---:|
| 160 | 36.0 | 15 ms | 22 ms | 0% | 19% / 46% | 229 MiB | 12% |
| 480 | 106.6 | 9 ms | 15 ms | 0% | 27% / 40% | 247 MiB | 22% |
| 800 | 176.2 | 9 ms | 15 ms | 0% | 37% / 49% | 276 MiB | 33% |
| 1,120 | 252.4 | 10 ms | 20 ms | 0% | 50% / 65% | 397 MiB | 49% |
| 1,440 | 318.3 | 14 ms | 65 ms | 0% | 59% / 72% | 439 MiB | 58% |
| 1,600 | 354.9 | 19 ms | 84 ms | 0% | 51% / 68% | 463 MiB | 50% |

During the sustained run, API memory stayed between about 300 and 500 MiB with no upward
trend (no leak), and every committed realtime event was delivered.

### Hardware and topology

| Property | Value |
|---|---|
| Date (UTC) | 2026-11-03 |
| Commit | `fc1c220` |
| Hosting | On-premise: one MacBook running the API, PostgreSQL, Redis, and the k6 load generator together |
| CPU | Apple M1, 8 cores (4 performance + 4 efficiency) |
| RAM | 8 GiB |
| OS | macOS 26.6.2 (arm64) |
| Runtime | Node.js 24.22.1, one API process, `APP_ENV=production` |
| PostgreSQL | 17.11, default configuration |
| Redis | 7.4.9 |
| Load generator | k6 2.3.0 (≈740 MiB at 1,600 users) |

### What the tests changed

The first measurement on this same machine broke the SLO at **200 users** (p95 1.5 s
rising to 8 s). Profiling the run found three server-side causes, all fixed before the
result above:

| Bottleneck found under load | Fix | Effect |
|---|---|---|
| Every vote took exclusive locks on the event and host rows, so voters queued | Shared locks for vote/suggest; advance, invitation removal, and blocks keep exclusive locks (all race tests still pass) | Vote p95 8 s → 35 ms |
| Each control event (77% of realtime traffic) re-checked every connected socket with ~6 queries each | Personal user/session rooms; events go only to owner and grantees; sessions revalidated in one query | Idle API CPU 120% → 0% |
| Outbox dispatched one event per transaction (~50/s) | Batches of 50 per transaction, background pump | Drain 50 → 1,800 events/s |

The resilience drill also caught one correctness bug: a PostgreSQL outage was reported as
`401`, which makes the app sign users out. It now returns a server error and sessions
survive the outage (see [`OPERATIONS.md`](OPERATIONS.md)).

### Limits and scaling

- **Next bottleneck:** the single Node.js event loop (about 65% of one core at 1,600
  users). The API is stateless, rate limits are shared in Redis, and the outbox uses
  `SKIP LOCKED`, so more API processes can run side by side. That is how to go beyond
  this figure; it was not measured here.
- **PostgreSQL** is the shared resource (about 70% of one core at 1,600 users with
  default settings).
- **Realistic think time** means a user produces about 0.2 requests per second. A
  workload of mostly idle, connected phones would support more users; a scripted
  client hammering the API without pauses would support fewer.

### Resilience and recovery (same host)

| Drill | Result |
|---|---|
| Redis stopped | Reads and writes continue (per-process limits); reconnects automatically. **PASS** |
| PostgreSQL stopped | Readiness `503`, liveness `200`, stable error body with no internals; recovers with no API restart; earlier data intact. **PASS** (15/15 checks) |
| Backup and restore (2,500-user database, 31 MB dump) | Dump 4 s, restore 3 s, identical row counts in 33 tables, audit immutability preserved. **PASS** |

## Method

**Workload (`load/capacity-mixed.js`).** Every k6 virtual user is one person using the
app, with their own verified account, session, and rate-limit budget. Each iteration:

1. reads the Track Vote queue of their room (25 users share a room: one public event and
   one collaborative playlist);
2. thinks 1–3 s, then does one of: **vote** (40%: suggest a track, think, vote),
   **edit the shared playlist** (35%: read, think, move an item at the read revision),
   or **control a friend's device** (25%: owners command their own DemoProvider device,
   friends command it through their grant);
3. thinks 1–3 s; 30% of iterations then hold a Socket.IO connection to the room for
   20–30 s and receive live updates, like a foregrounded app.

The first iteration also sends app telemetry. Realistic think time means one user
produces roughly 0.2 requests per second; concurrent users, not raw request rate, is
the meaningful capacity unit for this product.

**Correctness under load.** A stale playlist move returning `409
PLAYLIST_REVISION_CONFLICT` is correct collaborative behavior, so it is counted as an
*expected conflict*, not a failure. Anything else unexpected (wrong status, timeout,
connection error) counts toward `unexpected_failures`.

**Service level objective (SLO).** A load level is supported only if, over the whole
window: p95 latency < 500 ms, p99 < 1500 ms, unexpected failures < 1%, and > 99% of
realtime room joins succeed. Every metric is reported per service.

**Profiles.** `step` adds 10% of the target every 2 minutes to find where the SLO breaks;
`sustained` holds a level for 10 minutes; `spike` doubles the load within 15 seconds and
returns; `soak` holds for 45 minutes to expose leaks.

**Fairness of the setup.** Production mode (`APP_ENV=production`), production
per-user rate limits, Redis-backed limits, one API process. Two deviations, both
because one machine plays every phone: access tokens last 2 hours instead of 15
minutes, and the per-IP Socket.IO authentication limit is raised (all virtual users
share one source address). The load generator runs on the same host as the API and
databases, so it consumes some of the CPU being measured; the figures are therefore
conservative for a dedicated server.

## Reproduce

```sh
make infra-up && make migration-run           # PostgreSQL, Redis, Mailpit
# start the API in production mode (see OPERATIONS.md), then:
CAPACITY_USERS=500 make capacity-setup         # 500 users, 250 delegated devices, 20 rooms
PROFILE=step TARGET_VUS=500 make capacity-load # find the knee
PROFILE=sustained TARGET_VUS=<knee> make capacity-load
PROFILE=spike TARGET_VUS=<knee> make capacity-load
make host-info                                 # paste next to the result
```

For per-window results, add `--out csv=metrics.csv.gz` to the k6 command and run
`node scripts/analyze-capacity.mjs metrics.csv.gz resources.csv 120`, where
`resources.csv` comes from `API_PID=<pid> sh scripts/sample-resources.sh` running
alongside.
