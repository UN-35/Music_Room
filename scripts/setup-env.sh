#!/usr/bin/env sh
set -eu

repository_root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
environment_file="$repository_root/.env"
template_file="$repository_root/.env.example"

if [ -e "$environment_file" ]; then
  printf '%s\n' '.env already exists; leaving it unchanged.'
  exit 0
fi

umask 077
temporary_file=$(mktemp "$repository_root/.env.setup.XXXXXX")
trap 'rm -f "$temporary_file"' EXIT HUP INT TERM

postgres_password=$(openssl rand -hex 24)
access_key=$(openssl rand -hex 32)
refresh_pepper=$(openssl rand -hex 32)
action_pepper=$(openssl rand -hex 32)
field_key=$(openssl rand -hex 32)

sed \
  -e "s|^POSTGRES_PASSWORD=.*|POSTGRES_PASSWORD=$postgres_password|" \
  -e "s|^DATABASE_URL=.*|DATABASE_URL=postgresql://music_room:$postgres_password@localhost:5432/music_room|" \
  -e "s|^REDIS_URL=.*|REDIS_URL=redis://localhost:6379|" \
  -e "s|^ACCESS_TOKEN_SIGNING_KEY=.*|ACCESS_TOKEN_SIGNING_KEY=$access_key|" \
  -e "s|^REFRESH_TOKEN_PEPPER=.*|REFRESH_TOKEN_PEPPER=$refresh_pepper|" \
  -e "s|^ACTION_TOKEN_PEPPER=.*|ACTION_TOKEN_PEPPER=$action_pepper|" \
  -e "s|^FIELD_ENCRYPTION_KEY=.*|FIELD_ENCRYPTION_KEY=$field_key|" \
  "$template_file" > "$temporary_file"

# Publish only a fully configured file, without replacing an existing environment.
if ! ln "$temporary_file" "$environment_file" 2>/dev/null; then
  if [ -e "$environment_file" ]; then
    printf '%s\n' '.env already exists; leaving it unchanged.'
    exit 0
  fi
  printf '%s\n' 'Could not create local .env.' >&2
  exit 1
fi

printf '%s\n' 'Created private local .env with generated development secrets.'
