#!/usr/bin/env bash
# Runs the QA test (app/integration_test/qa_test.dart) on a test iPhone: a
# simulator that this script makes, starts and deletes. Needs Flutter and a Mac
# with Xcode.
#   scripts/qa-iphone.sh
set -euo pipefail

phone_name="qa-iphone"
phone_model="iPhone 17"

# Prints the new phone's id. It has the newest iOS that this Xcode has.
make_phone() {
  xcrun simctl create "$phone_name" "$phone_model"
}

delete_phone() {
  # It may already be gone, which must not hide the test's result.
  xcrun simctl shutdown "$phone_id" || true
  xcrun simctl delete "$phone_id" || true
}

# What the app and iOS said about it. Flutter only says that the app is gone.
print_phone_log() {
  echo "The end of the test iPhone's log:"
  xcrun simctl spawn "$phone_id" log show --last 3m --style compact \
    --predicate 'process == "Runner"' | tail -n 200 || true
}

main() {
  cd "$(dirname "$0")/../app"
  flutter pub get --enforce-lockfile

  phone_id=$(make_phone)
  trap delete_phone EXIT
  # It starts while the app is built.
  xcrun simctl boot "$phone_id"
  # Built first: the test's own time limit would count the build.
  flutter build ios --debug --simulator
  xcrun simctl bootstatus "$phone_id"

  if ! flutter test integration_test/qa_test.dart --device-id "$phone_id"; then
    print_phone_log
    exit 1
  fi
}

main "$@"
