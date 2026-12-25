#!/usr/bin/env bash
# Builds the debug APK, to catch a broken Gradle setup on the pull request
# instead of at release. Needs Flutter and the Android SDK.
#   scripts/build-debug-apk.sh
set -euo pipefail

main() {
  cd "$(dirname "$0")/.."
  if [ ! -f app/pubspec.yaml ]; then
    echo "No app/pubspec.yaml yet: nothing to build."
    exit 0
  fi
  cd app
  # The checkout belongs to another user than the container's root.
  git config --global --add safe.directory '*'
  flutter pub get --enforce-lockfile
  flutter build apk --debug
}

main "$@"
