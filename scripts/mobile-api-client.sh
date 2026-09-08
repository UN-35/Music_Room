#!/bin/sh
set -eu

root_dir=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
output_dir="$root_dir/packages/api-client-dart"
mode=${1:-generate}
wrapper_version=2.25.2

generate() {
  target=$1
  npx --yes "@openapitools/openapi-generator-cli@$wrapper_version" generate \
    -i "$root_dir/openapi/music-room.yaml" \
    -g dart \
    -o "$target" \
    --global-property=apiTests=false,modelTests=false,apiDocs=false,modelDocs=false \
    --openapi-generator-ignore-list=git_push.sh,.travis.yml,README.md \
    --additional-properties=pubName=music_room_api,pubVersion=0.1.0,pubDescription=Generated_Music_Room_REST_contract,nullSafe=true \
    >/dev/null
  dart format --output=write "$target/lib" >/dev/null
}

case "$mode" in
  generate)
    generate "$output_dir"
    ;;
  check)
    temporary_dir=$(mktemp -d)
    trap 'rm -rf "$temporary_dir"' EXIT HUP INT TERM
    generate "$temporary_dir"
    diff -ru "$temporary_dir/lib" "$output_dir/lib"
    cmp "$temporary_dir/pubspec.yaml" "$output_dir/pubspec.yaml"
    cmp "$temporary_dir/analysis_options.yaml" "$output_dir/analysis_options.yaml"
    ;;
  *)
    printf '%s\n' "Usage: $0 [generate|check]" >&2
    exit 2
    ;;
esac
