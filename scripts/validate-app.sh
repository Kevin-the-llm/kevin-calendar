#!/usr/bin/env bash
# validate-app.sh -- the app checks: the analyzer and the Dart tests.
# CI runs this file, so a new app check is an edit here, not to the workflow.
#
#   ./scripts/validate-app.sh    # from anywhere; needs Flutter 3.50 on PATH
#                                # (scripts/install-flutter.sh prints where)
set -euo pipefail

main() {
  cd "$(dirname "$0")/.."
  if [ ! -f app/pubspec.yaml ]; then
    echo "No app/pubspec.yaml yet: nothing to check."
    exit 0
  fi
  cd app
  if [ -n "${GITHUB_ACTIONS:-}" ]; then
    # The checkout belongs to another user than the container's root.
    git config --global --add safe.directory '*'
  fi

  flutter pub get --enforce-lockfile
  flutter analyze --no-fatal-infos
  flutter test
  echo "All app checks passed."
}

main "$@"
