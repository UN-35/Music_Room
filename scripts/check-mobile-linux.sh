#!/usr/bin/env sh
set -eu

if [ "$(uname -s)" != Linux ]; then
  printf '%s\n' 'Reference screenshot validation requires Linux. Use make mobile-check for native development checks.' >&2
  exit 1
fi

repository_root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
mobile_directory=${MUSIC_ROOM_MOBILE_DIRECTORY:-"$repository_root/apps/mobile"}
flutter_command=${MUSIC_ROOM_FLUTTER_COMMAND:-flutter}
flutter_path=$(command -v "$flutter_command")
dart_command="$(dirname -- "$flutter_path")/dart"

version_json=$("$flutter_command" --no-version-check --version --machine)
version=$(printf '%s\n' "$version_json" | sed -n 's/.*"frameworkVersion": "\([^"]*\)".*/\1/p')
if [ "$version" != 3.47.2 ]; then
  printf '%s\n' 'Reference screenshot validation requires Flutter 3.47.2.' >&2
  exit 1
fi
printf '%s\n' "$version_json"
uname -srm

cd "$mobile_directory"
"$flutter_command" --no-version-check pub get --enforce-lockfile
"$dart_command" format --output=none --set-exit-if-changed lib test integration_test
"$flutter_command" --no-version-check analyze --no-pub
"$flutter_command" --no-version-check test --no-pub --reporter expanded
