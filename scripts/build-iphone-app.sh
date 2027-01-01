#!/usr/bin/env bash
# Builds the iPhone app as for a real iPhone, but not signed, to catch a broken
# Xcode project on the pull request. Needs Flutter and a Mac with Xcode.
#   scripts/build-iphone-app.sh
set -euo pipefail

main() {
  cd "$(dirname "$0")/../app"
  flutter pub get --enforce-lockfile
  flutter build ios --release --no-codesign
}

main "$@"
