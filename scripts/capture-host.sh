#!/bin/sh
# Prints the host characteristics that the subject (V.7) requires next to every
# capacity claim: hardware, OS, runtime versions, topology, and the tested commit.
set -eu

os=$(uname -s)
if [ "$os" = Darwin ]; then
  cpu=$(sysctl -n machdep.cpu.brand_string)
  cores=$(sysctl -n hw.ncpu)
  ram_gib=$(( $(sysctl -n hw.memsize) / 1073741824 ))
  os_name="macOS $(sw_vers -productVersion)"
else
  cpu=$(awk -F': ' '/model name/ {print $2; exit}' /proc/cpuinfo)
  cores=$(nproc)
  ram_gib=$(( $(awk '/MemTotal/ {print $2}' /proc/meminfo) / 1048576 ))
  os_name=$(. /etc/os-release && printf '%s' "$PRETTY_NAME")
fi
version() { command -v "$1" >/dev/null 2>&1 && "$@" 2>&1 | head -1 || echo "not installed"; }

cat <<EOF
| Property | Value |
|---|---|
| Date (UTC) | $(date -u +%Y-%m-%dT%H:%MZ) |
| Commit | $(git rev-parse --short HEAD)$(git diff --quiet && echo "" || echo " (+ local changes)") |
| Hosting | ${CAPACITY_HOSTING:-on-premise single host (API, PostgreSQL, Redis, and load generator co-located)} |
| CPU | $cpu, $cores logical cores |
| RAM | $ram_gib GiB |
| OS | $os_name ($(uname -m)) |
| Node.js | $(version node --version) |
| PostgreSQL | ${CAPACITY_POSTGRES:-$(version postgres --version)} |
| Redis | ${CAPACITY_REDIS:-$(version redis-server --version)} |
| k6 | $(version k6 version) |
| API processes | ${CAPACITY_API_PROCESSES:-1 Node.js process, production mode} |
EOF
