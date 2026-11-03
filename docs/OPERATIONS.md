# Operations runbook

How to deploy, observe, back up, and recover Music Room. The commands assume the
repository root and an `.env` created by `make setup`. Measured capacity and the SLO
are in [`CAPACITY.md`](CAPACITY.md).

## Topology

| Component | Role | State | Failure effect |
|---|---|---|---|
| NestJS API (`apps/api`) | REST `/v1`, Socket.IO `/events`, outbox dispatcher, control worker | Stateless | Clients retry; any instance can serve any request. |
| PostgreSQL 17 | Single source of truth: users, sessions, services, outbox, audit | Authoritative | Readiness `503`; writes fail with the stable error body; recovers by itself. |
| Redis 7 | Shared rate-limit counters only | Ephemeral | Readiness `degraded`; API keeps serving with per-process limits. |
| SMTP (Mailpit locally) | Verification and reset emails | None | Registration/reset emails delayed; everything else works. |

Nothing durable lives in Redis or in the API process, so both can be restarted or
replaced at any time. Back up PostgreSQL only.

## Deploy

```sh
git clone <repository> music-room && cd music-room
make setup            # .env with generated secrets, locked dependencies
make infra-up         # PostgreSQL, Redis, Mailpit with health checks
make migration-run    # explicit, reviewed TypeORM migrations
cd apps/api && npm run build && APP_ENV=production node dist/main.js
```

Production settings that must change from the development `.env`:

- `APP_ENV=production` (HSTS, redacted audit metadata instead of rejection).
- `API_PUBLIC_URL` and every `CORS_ALLOWED_ORIGINS` entry on HTTPS.
- `TRUST_PROXY_HOPS` equal to the number of trusted proxies in front of the API.
- Real SMTP credentials; rotate every generated secret if it was ever shared.
- Terminate TLS in front of the API; the mobile app must use `https://`.

To scale out, run more API processes behind a load balancer with sticky sessions for
Socket.IO polling (WebSocket transport needs none). Rate limits are shared through
Redis, and delivery is coordinated through the PostgreSQL outbox (`SKIP LOCKED`).

## Observe

| Signal | Where | Action threshold |
|---|---|---|
| Liveness | `GET /v1/health` | Not `200` → restart the process. |
| Readiness | `GET /v1/health/ready` | `503` → PostgreSQL unreachable; `degraded` → Redis down. |
| Request outcome | `audit_logs` (`outcome` = `denied` / `failed`) | Rising `failed` share → check logs by `request_id`. |
| Errors | API stdout, `Unexpected request failure requestId=…` | Any sustained rate; correlate by `x-request-id`. |
| Latency | Load balancer metrics, or `make capacity-load PROFILE=smoke` | p95 above 500 ms (the SLO). |
| Rate limiting | `429` responses, `Redis rate limiting unavailable` warnings | Unexpected `429` on normal use → review limits. |

Useful queries:

```sql
-- Failures and denials per action over the last hour
SELECT action, outcome, count(*) FROM audit_logs
WHERE created_at > now() - interval '1 hour' AND outcome IN ('denied', 'failed')
GROUP BY 1, 2 ORDER BY 3 DESC;

-- Undelivered realtime events (should stay near zero)
SELECT count(*) FROM outbox_events WHERE published_at IS NULL;
```

## Back up and restore

```sh
# Verified drill: dump, restore into an isolated database, compare every table
DATABASE_URL=postgresql://music_room:<password>@127.0.0.1:5432/music_room \
  make backup-restore-check
```

The dump is kept under `backups/` (ignored by Git, mode `0600`). To restore for real,
stop the API, then:

```sh
dropdb music_room && createdb -O music_room music_room
pg_restore --no-owner --exit-on-error --dbname=music_room backups/<file>.dump
make migration-run    # no-op when the dump is current; applies newer migrations otherwise
```

Audit rows stay immutable after a restore (the triggers are part of the dump).

## Recover from dependency outages

```sh
# Verified drill against a running API; uses Compose by default
API_URL=http://127.0.0.1:3000 TOKEN=<access token> make resilience-check
```

| Outage | Expected behavior | Operator action |
|---|---|---|
| Redis | Reads and writes continue; limits become per process. | Restart Redis; the API reconnects automatically. |
| PostgreSQL | Readiness `503`, liveness `200`, writes return `500` with no internal details. | Restore PostgreSQL; the API recovers without a restart. |
| DemoProvider / external provider | Commands fail with provider-neutral codes; last known device state is kept. | Nothing to recover; later commands proceed. |
| API process | Clients reconnect and resync from REST. | Restart; the control worker reclaims expired leases without repeating provider calls. |

## Retention

Audit rows older than `AUDIT_RETENTION_DAYS` (default 365) are removed only by the
retention job, which appends its own evidence row. Verification and reset tokens expire
on their own and are single-use.
