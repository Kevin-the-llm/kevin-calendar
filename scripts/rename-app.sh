#!/usr/bin/env bash
# Gives a new repo's app its own name. Run it once, before the first release:
# the id becomes the Android application id, which can't change after that.
#
#   scripts/rename-app.sh kevincalendar "Kevin Calendar"
set -euo pipefail

old_id="kevintemplate"
old_title="Kevin Template"

# The id has to be a valid Dart package name and Android package segment.
check_id() {
  if [[ ! "$1" =~ ^[a-z][a-z0-9_]*$ ]]; then
    echo "The id may hold only a-z, 0-9 and _, and starts with a letter: $1" >&2
    exit 2
  fi
}

# The title goes into XML, JSON, HTML and Dart, so quotes and markup are out.
check_title() {
  if [[ ! "$1" =~ ^[A-Za-z0-9\ -]+$ ]]; then
    echo "The title may hold only letters, digits, spaces and dashes: $1" >&2
    exit 2
  fi
}

replace_in_app() {
  local old_text="$1"
  local new_text="$2"
  local file
  git grep -lI --untracked "$old_text" -- app | while read -r file; do
    sed -i "s/$old_text/$new_text/g" "$file"
  done
}

main() {
  if [ $# -ne 2 ]; then
    echo "usage: $0 ID TITLE" >&2
    exit 2
  fi
  local new_id="$1"
  local new_title="$2"
  check_id "$new_id"
  check_title "$new_title"
  cd "$(dirname "$0")/.."

  local kotlin_directory="app/android/app/src/main/kotlin/io/github/kevin_the_llm"
  if [ ! -d "$kotlin_directory/$old_id" ]; then
    echo "The app already has its own name." >&2
    exit 1
  fi
  mv "$kotlin_directory/$old_id" "$kotlin_directory/$new_id"
  replace_in_app "$old_id" "$new_id"
  replace_in_app "$old_title" "$new_title"
  echo "Renamed the app to $new_title (io.github.kevin_the_llm.$new_id)"
}

main "$@"
