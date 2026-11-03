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
metadata_file="$mobile_directory/.metadata"
gradle_script="$mobile_directory/android/gradlew"
gradle_jar="$mobile_directory/android/gradle/wrapper/gradle-wrapper.jar"

if [ -x "$gradle_script" ] && [ -f "$gradle_jar" ]; then
  exit 0
fi

backup_directory=$(mktemp -d)
cp "$lock_file" "$backup_directory/pubspec.lock"
if [ -f "$metadata_file" ]; then
  cp "$metadata_file" "$backup_directory/metadata"
fi

restore_project_files() {
  cp "$backup_directory/pubspec.lock" "$lock_file"
  if [ -f "$backup_directory/metadata" ]; then
    cp "$backup_directory/metadata" "$metadata_file"
  fi
  rm -rf "$backup_directory"
}
trap restore_project_files EXIT HUP INT TERM

cd "$mobile_directory"
"$flutter_command" create \
  --platforms=android \
  --org=com.musicroom \
  --project-name=app \
  --no-pub \
  .

test -x "$gradle_script"
test -f "$gradle_jar"
