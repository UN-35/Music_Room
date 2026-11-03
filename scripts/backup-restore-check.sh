#!/bin/sh
# PostgreSQL backup and restore drill (M11). Dumps the live database, restores it into
# a fresh isolated database, and proves the restore is complete: identical row counts
# for every application table, and the audit immutability triggers still enforced.
#
# Usage: DATABASE_URL=postgresql://user:pass@host:5432/music_room sh scripts/backup-restore-check.sh
# Requires pg_dump, pg_restore, and psql 17 (in the Compose image:
#   docker compose --env-file .env -f infra/compose.yaml exec postgres sh).
# BACKUP_DIR defaults to ./backups (ignored by Git); the dump is kept for reuse.
set -eu

source_url=${DATABASE_URL:?DATABASE_URL is required}
backup_dir=${BACKUP_DIR:-backups}
stamp=$(date -u +%Y%m%dT%H%M%SZ)
dump="$backup_dir/music_room-$stamp.dump"
restore_db="music_room_restore_${stamp%Z}"
restore_db=$(printf '%s' "$restore_db" | tr 'A-Z' 'a-z')
admin_url=$(printf '%s' "$source_url" | sed -E 's#/[^/?]+(\?|$)#/postgres\1#')
restore_url=$(printf '%s' "$source_url" | sed -E "s#/[^/?]+(\\?|\$)#/$restore_db\\1#")

mkdir -p "$backup_dir"
umask 077

echo "== Backup"
start=$(date +%s)
pg_dump --format=custom --no-owner --file="$dump" "$source_url"
echo "  $dump ($(du -h "$dump" | cut -f1)) in $(( $(date +%s) - start ))s"

echo "== Restore into isolated database $restore_db"
psql -q -v ON_ERROR_STOP=1 "$admin_url" -c "CREATE DATABASE $restore_db"
cleanup() { psql -q "$admin_url" -c "DROP DATABASE IF EXISTS $restore_db WITH (FORCE)" >/dev/null 2>&1 || true; }
[ "${KEEP_RESTORE:-0}" = 1 ] || trap cleanup EXIT
start=$(date +%s)
pg_restore --no-owner --exit-on-error --dbname="$restore_url" "$dump"
echo "  restored in $(( $(date +%s) - start ))s"

echo "== Verify"
counts() {
  psql -At "$1" -c "
    SELECT string_agg(format('%s=%s', table_name,
      (xpath('/row/c/text()', query_to_xml(format('SELECT count(*) AS c FROM %I', table_name), false, true, '')))[1]::text),
      ' ' ORDER BY table_name)
    FROM information_schema.tables
    WHERE table_schema = 'public' AND table_type = 'BASE TABLE'"
}
source_counts=$(counts "$source_url")
restore_counts=$(counts "$restore_url")
tables=$(printf '%s' "$source_counts" | wc -w | tr -d ' ')
if [ "$source_counts" = "$restore_counts" ]; then
  echo "  PASS  row counts identical across $tables tables"
else
  echo "  FAIL  row counts differ"; echo "  source:  $source_counts"; echo "  restore: $restore_counts"; exit 1
fi
if psql -q "$restore_url" -c "UPDATE audit_logs SET outcome = 'failed' WHERE id = (SELECT id FROM audit_logs LIMIT 1)" >/dev/null 2>&1; then
  echo "  FAIL  restored audit log accepted an update"; exit 1
fi
echo "  PASS  restored audit log is still immutable"
migrations=$(psql -At "$restore_url" -c "SELECT count(*) FROM migrations")
echo "  PASS  $migrations migrations recorded in the restored schema"
echo
echo "Backup/restore drill: PASS (dump kept at $dump)"
