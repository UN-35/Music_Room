#!/bin/sh
# Samples CPU and memory of the capacity-test processes every INTERVAL seconds into a
# CSV, until the k6 process exits. CPU is percent of one core (800 = 8 cores busy).
#   API_PID=<pid> OUT=/tmp/resources.csv sh scripts/sample-resources.sh
set -eu
out=${OUT:-/tmp/music-room-resources.csv}
interval=${INTERVAL:-5}
api_pid=${API_PID:?API_PID is required}

sum() { # pattern -> "cpu rss_mib"
  ps -axo pcpu=,rss=,command= | awk -v pattern="$1" '
    $0 ~ pattern && $0 !~ /awk/ { cpu += $1; rss += $2 }
    END { printf "%.1f,%.0f", cpu, rss / 1024 }'
}

echo "time,api_cpu,api_mib,postgres_cpu,postgres_mib,redis_cpu,redis_mib,k6_cpu,k6_mib,load_avg_1m,free_mib" > "$out"
started=0
while :; do
  if pgrep -x k6 >/dev/null; then started=1; elif [ "$started" = 1 ]; then break; fi
  api=$(ps -o pcpu=,rss= -p "$api_pid" | awk '{printf "%.1f,%.0f", $1, $2 / 1024}')
  load=$(sysctl -n vm.loadavg 2>/dev/null | awk '{print $2}' || awk '{print $1}' /proc/loadavg)
  free=$(vm_stat 2>/dev/null | awk '/Pages free|Pages inactive/ {gsub(/\./, "", $NF); pages += $NF} END {printf "%.0f", pages * 16384 / 1048576}')
  echo "$(date -u +%H:%M:%S),$api,$(sum 'postgres'),$(sum 'redis-server'),$(sum 'k6 run'),$load,$free" >> "$out"
  sleep "$interval"
done
