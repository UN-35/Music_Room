#!/usr/bin/env sh
set -eu

repository_root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
test_root=$(mktemp -d)
trap 'rm -rf "$test_root"' EXIT HUP INT TERM
mkdir -p "$test_root/scripts" "$test_root/bin"
cp "$repository_root/scripts/setup-env.sh" "$test_root/scripts/"
cp "$repository_root/.env.example" "$test_root/"

sh "$test_root/scripts/setup-env.sh" > /dev/null
test "$(ls -l "$test_root/.env" | awk '{print $1}')" = '-rw-------'
(
  . "$test_root/.env"
  test "${#POSTGRES_PASSWORD}" -eq 48
  test "$DATABASE_URL" = "postgresql://music_room:$POSTGRES_PASSWORD@localhost:5432/music_room"
  for secret in "$ACCESS_TOKEN_SIGNING_KEY" "$REFRESH_TOKEN_PEPPER" \
    "$ACTION_TOKEN_PEPPER" "$FIELD_ENCRYPTION_KEY"; do
    test "${#secret}" -eq 64
  done
)
cp "$test_root/.env" "$test_root/expected"
sh "$test_root/scripts/setup-env.sh" > /dev/null
cmp "$test_root/.env" "$test_root/expected"

# A failed secret generator must not leave a partial environment behind.
rm "$test_root/.env"
printf '#!/bin/sh\nexit 1\n' > "$test_root/bin/openssl"
chmod +x "$test_root/bin/openssl"
if PATH="$test_root/bin:$PATH" sh "$test_root/scripts/setup-env.sh" > /dev/null 2>&1; then
  printf '%s\n' 'Setup unexpectedly succeeded without generated secrets.' >&2
  exit 1
fi
test ! -e "$test_root/.env"
test -z "$(find "$test_root" -name '.env.setup.*' -print)"
printf '%s\n' 'Environment setup: creation, permissions, preservation, and failure cleanup passed.'
