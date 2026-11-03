#!/usr/bin/env sh
set -eu

repository_root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
test_root=$(mktemp -d)
trap 'rm -rf "$test_root"' EXIT HUP INT TERM
mobile_directory="$test_root/apps/mobile"
mkdir -p "$mobile_directory"
printf '%s\n' 'locked dependencies' > "$test_root/expected-lock"
printf '%s\n' 'platforms: android, web' > "$test_root/expected-metadata"

cat > "$test_root/flutter" <<'SH'
#!/usr/bin/env sh
set -eu
printf '%s\n' 'regenerated lock' > pubspec.lock
printf '%s\n' 'platforms: android' > .metadata
if [ "${WRAPPER_TEST_FAILURE:-false}" = true ]; then exit 42; fi
mkdir -p android/gradle/wrapper
printf '#!/bin/sh\n' > android/gradlew
chmod +x android/gradlew
printf '%s\n' 'fixture jar' > android/gradle/wrapper/gradle-wrapper.jar
SH
chmod +x "$test_root/flutter"

for failure in true false; do
  cp "$test_root/expected-lock" "$mobile_directory/pubspec.lock"
  cp "$test_root/expected-metadata" "$mobile_directory/.metadata"
  status=0
  MUSIC_ROOM_ROOT="$test_root" MUSIC_ROOM_FLUTTER_COMMAND="$test_root/flutter" \
    WRAPPER_TEST_FAILURE="$failure" sh "$repository_root/scripts/ensure-android-wrapper.sh" || status=$?
  if [ "$failure" = true ]; then test "$status" -eq 42; else test "$status" -eq 0; fi
  cmp "$test_root/expected-lock" "$mobile_directory/pubspec.lock"
  cmp "$test_root/expected-metadata" "$mobile_directory/.metadata"
done
test -x "$mobile_directory/android/gradlew"
test -f "$mobile_directory/android/gradle/wrapper/gradle-wrapper.jar"
printf '%s\n' 'Android wrapper setup preserves locked dependencies and Android/Web metadata on success and failure.'
