#!/bin/sh
# Dependency outage and recovery drill (M11). Verifies that:
#   - a Redis outage degrades readiness but keeps reads and writes working;
#   - a PostgreSQL outage fails readiness (503), keeps liveness, returns the stable
#     error shape, and the API recovers by itself once PostgreSQL returns;
#   - data committed before an outage is intact afterwards.
#
# Usage: API_URL=http://127.0.0.1:3000 TOKEN=<access token> sh scripts/resilience-check.sh
# Dependency control defaults to the Compose services; override for other hosts:
#   PG_STOP / PG_START / REDIS_STOP / REDIS_START
set -eu

api=${API_URL:-http://127.0.0.1:3000}
token=${TOKEN:?TOKEN must be a valid access token}
compose="docker compose --env-file .env -f infra/compose.yaml"
pg_stop=${PG_STOP:-"$compose stop postgres"}
pg_start=${PG_START:-"$compose start postgres"}
redis_stop=${REDIS_STOP:-"$compose stop redis"}
redis_start=${REDIS_START:-"$compose start redis"}
failures=0

status() { curl -s -o /dev/null -w '%{http_code}' "$@"; }
body() { curl -s "$@"; }
auth() { printf 'Authorization: Bearer %s' "$token"; }
pass() { printf '  PASS  %s\n' "$1"; }
fail() { printf '  FAIL  %s\n' "$1"; failures=$((failures + 1)); }
expect() { # description expected actual
  if [ "$2" = "$3" ]; then pass "$1 ($3)"; else fail "$1 (expected $2, got $3)"; fi
}
create_playlist() {
  curl -s -o /dev/null -w '%{http_code}' -X POST "$api/v1/playlists" \
    -H "$(auth)" -H 'content-type: application/json' \
    -H 'x-installation-id: resilience-drill' -H 'x-client-platform: script' \
    -H 'x-client-device: resilience' -H 'x-client-app-version: drill' \
    -d "{\"title\":\"Resilience $1\",\"visibility\":\"private\"}"
}
wait_ready() { # seconds expected_status
  i=0
  while [ "$i" -lt "$1" ]; do
    [ "$(status "$api/v1/health/ready")" = "$2" ] && { echo "$i"; return 0; }
    sleep 1; i=$((i + 1))
  done
  echo "timeout"
}

echo "== Baseline"
expect "readiness" 200 "$(status "$api/v1/health/ready")"
expect "authenticated write" 201 "$(create_playlist baseline)"
before=$(body -H "$(auth)" "$api/v1/playlists/mine" | grep -o '"id"' | wc -l | tr -d ' ')

echo "== Redis outage"
sh -c "$redis_stop" >/dev/null
sleep 2
ready=$(body "$api/v1/health/ready")
case $ready in *'"redis":"down"'*) pass "readiness reports redis down" ;; *) fail "readiness during redis outage: $ready" ;; esac
expect "readiness stays available" 200 "$(status "$api/v1/health/ready")"
expect "write still succeeds (local rate-limit fallback)" 201 "$(create_playlist redis-outage)"
expect "read still succeeds" 200 "$(status -H "$(auth)" "$api/v1/playlists/mine")"
sh -c "$redis_start" >/dev/null
recovered=0
for _ in $(seq 1 30); do
  case $(body "$api/v1/health/ready") in *'"redis":"up"'*) recovered=1; break ;; esac
  sleep 1
done
[ "$recovered" = 1 ] && pass "redis reconnects automatically" || fail "redis did not reconnect within 30s"

echo "== PostgreSQL outage"
sh -c "$pg_stop" >/dev/null
sleep 2
expect "readiness fails" 503 "$(status "$api/v1/health/ready")"
expect "liveness stays up" 200 "$(status "$api/v1/health")"
code=$(create_playlist pg-outage)
case $code in 5*) pass "write fails with server error ($code)" ;; *) fail "write during outage returned $code" ;; esac
err=$(body -H "$(auth)" "$api/v1/playlists/mine")
case $err in *'"requestId"'*) pass "error keeps the stable JSON shape" ;; *) fail "unexpected error body: $err" ;; esac
case $err in *postgres*|*ECONNREFUSED*|*SELECT*|*at\ *) fail "error leaks internals: $err" ;; *) pass "error leaks no internals" ;; esac
sh -c "$pg_start" >/dev/null
seconds=$(wait_ready 90 200)
[ "$seconds" != timeout ] && pass "API recovers without restart (${seconds}s)" || fail "API did not recover within 90s"
expect "write after recovery" 201 "$(create_playlist recovered)"
after=$(body -H "$(auth)" "$api/v1/playlists/mine" | grep -o '"id"' | wc -l | tr -d ' ')
[ "$after" -ge $((before + 2)) ] && pass "pre-outage data intact ($before -> $after ids)" || fail "data mismatch ($before -> $after ids)"

echo
if [ "$failures" -eq 0 ]; then echo "Resilience drill: PASS"; else echo "Resilience drill: $failures FAILED"; exit 1; fi
