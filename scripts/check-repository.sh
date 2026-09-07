#!/usr/bin/env sh
set -eu

tracked_environment_files=$(git ls-files | awk '
  /(^|\/)\.env($|\.)/ && $0 !~ /\.env\.example$/ { print }
')
if [ -n "$tracked_environment_files" ]; then
  printf '%s\n' 'Refusing tracked environment files:' >&2
  printf '%s\n' "$tracked_environment_files" >&2
  exit 1
fi

tracked_dependency_outputs=$(git ls-files | awk -F/ '
  {
    for (field_index = 1; field_index <= NF; field_index++) {
      if ($field_index == "node_modules" || $field_index == ".dart_tool" ||
          $field_index == ".pub-cache" || $field_index == "dist" ||
          $field_index == "build" || $field_index == "coverage") {
        print
        break
      }
    }
  }
')
if [ -n "$tracked_dependency_outputs" ]; then
  printf '%s\n' 'Refusing tracked dependency/build outputs:' >&2
  printf '%s\n' "$tracked_dependency_outputs" >&2
  exit 1
fi

git diff --check
printf '%s\n' 'Repository tracked-file policy: ok'
