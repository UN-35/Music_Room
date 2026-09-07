#!/usr/bin/env sh
set -eu

if [ -n "${MUSIC_ROOM_ROOT:-}" ]; then
  repository_root=$MUSIC_ROOM_ROOT
else
  repository_root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
fi
mobile_directory="$repository_root/apps/mobile"
flutter_command=${MUSIC_ROOM_FLUTTER_COMMAND:-flutter}
lock_file="$mobile_directory/pubspec.lock"
gradle_script="$mobile_directory/android/gradlew"
gradle_jar="$mobile_directory/android/gradle/wrapper/gradle-wrapper.jar"

if [ -x "$gradle_script" ] && [ -f "$gradle_jar" ]; then
  exit 0
fi

lock_backup=$(mktemp)
cp "$lock_file" "$lock_backup"

restore_lock() {
  cp "$lock_backup" "$lock_file"
  rm -f "$lock_backup"
}
trap restore_lock EXIT HUP INT TERM

cd "$mobile_directory"
"$flutter_command" create \
  --platforms=android \
  --org=com.musicroom \
  --project-name=app \
  --no-pub \
  .

test -x "$gradle_script"
test -f "$gradle_jar"
