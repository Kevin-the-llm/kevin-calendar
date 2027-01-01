#!/usr/bin/env bash
# Runs the QA test (app/integration_test/qa_test.dart) on a test phone: an
# Android emulator that this script makes, starts and stops. Needs Flutter,
# the Android SDK in ANDROID_HOME, and a machine with KVM (/dev/kvm).
#   scripts/qa-phone.sh
set -euo pipefail

phone_name="qa-phone"
# The emulator listens on the port in this name.
phone_serial="emulator-5554"
system_image="system-images;android-35;google_apis;x86_64"
sdk_tools="$ANDROID_HOME/cmdline-tools/latest/bin"
adb="$ANDROID_HOME/platform-tools/adb"
boot_timeout_seconds=600
# Without this, avdmanager and the emulator can look in different folders.
export ANDROID_AVD_HOME="$HOME/.android/avd"

download_phone_software() {
  # sdkmanager asks about each license. "yes" ends with an error once
  # sdkmanager stops reading, so pipefail must not see it.
  (yes || true) | "$sdk_tools/sdkmanager" --install emulator platform-tools "$system_image" > /dev/null
}

# Google's server sometimes cuts a download short.
install_phone_software() {
  local try
  for try in 1 2 3; do
    if download_phone_software; then
      return
    fi
    echo "Download $try of the test phone's software failed." >&2
    sleep 5
  done
  exit 1
}

make_phone() {
  mkdir -p "$ANDROID_AVD_HOME"
  # "no" answers its question about a custom hardware profile.
  echo no | "$sdk_tools/avdmanager" create avd --force \
    --name "$phone_name" --package "$system_image" --device pixel_6
}

start_phone() {
  "$ANDROID_HOME/emulator/emulator" -avd "$phone_name" -port 5554 \
    -no-window -no-audio -no-boot-anim -no-snapshot -gpu swiftshader_indirect &
  emulator_pid=$!
  trap stop_phone EXIT
}

stop_phone() {
  # The emulator may already be gone, which must not hide the test's result.
  kill "$emulator_pid" 2> /dev/null || true
}

wait_until_phone_is_ready() {
  local deadline=$((SECONDS + boot_timeout_seconds))
  local boot_completed=""
  while [ "$boot_completed" != "1" ]; do
    if ! kill -0 "$emulator_pid" 2> /dev/null; then
      echo "The test phone stopped while starting." >&2
      exit 1
    fi
    if [ "$SECONDS" -ge "$deadline" ]; then
      echo "The test phone did not start in $boot_timeout_seconds seconds." >&2
      exit 1
    fi
    sleep 2
    # adb fails until the phone answers.
    boot_completed=$("$adb" -s "$phone_serial" shell getprop sys.boot_completed 2> /dev/null || true)
  done
}

# Why Android ended the app, if it did. Flutter only says that the app is gone.
print_phone_log() {
  echo "The end of the test phone's log:"
  "$adb" -s "$phone_serial" logcat -d -b main,system,crash -s \
    ActivityManager:I AndroidRuntime:E DEBUG:F flutter:I lowmemorykiller:I | tail -n 200 || true
}

# Other apps on the phone must not get the login. The adb shell is no Kevin app.
check_stranger_gets_no_login() {
  local login_address="content://io.github.kevin_the_llm.kevincalendar.login"
  local answer
  answer=$("$adb" -s "$phone_serial" shell content call --uri "$login_address" --method borrow 2>&1 || true)
  if ! grep -q "Only Kevin apps signed with the same key may ask" <<< "$answer"; then
    echo "The app did not refuse a stranger who asked for the login. It said: $answer" >&2
    exit 1
  fi
}

# Shows both widgets with what the test gave them, and looks for its words. They
# need a moment to load, so it looks a few times.
check_widgets() {
  local app_id="io.github.kevin_the_llm.kevincalendar"
  local screen="/sdcard/widgets.xml"
  local this_month words_on_screen try
  # The demo lives in Paris.
  this_month=$(LC_ALL=C TZ=Europe/Paris date "+%B %Y")
  "$adb" -s "$phone_serial" shell appwidget grantbind --package "$app_id" --user 0
  "$adb" -s "$phone_serial" shell am start -W -n "$app_id/.WidgetTestActivity"
  for try in 1 2 3 4 5 6; do
    sleep 5
    "$adb" -s "$phone_serial" shell uiautomator dump "$screen" > /dev/null || true
    words_on_screen=$("$adb" -s "$phone_serial" shell cat "$screen" || true)
    if grep -q "All day, Family" <<< "$words_on_screen" && grep -q "$this_month" <<< "$words_on_screen"; then
      echo "Both widgets show the calendar."
      return
    fi
  done
  echo "The widgets do not show the calendar. They show: $words_on_screen" >&2
  exit 1
}

main() {
  cd "$(dirname "$0")/.."
  if [ ! -f app/integration_test/qa_test.dart ]; then
    echo "No app/integration_test/qa_test.dart yet: nothing to test."
    exit 0
  fi
  install_phone_software
  make_phone

  cd app
  flutter pub get --enforce-lockfile
  # Built before the phone starts: the first Gradle build is slow, and the
  # test's own time limit would count it.
  flutter build apk --debug --target-platform android-x64

  start_phone
  wait_until_phone_is_ready
  # With all permissions, so that Android asks nothing during the test.
  "$adb" -s "$phone_serial" install -g build/app/outputs/flutter-apk/app-debug.apk
  check_stranger_gets_no_login
  # The app stays, because the widgets show what the test gave them.
  if ! flutter test integration_test/qa_test.dart --no-uninstall --device-id "$phone_serial"; then
    print_phone_log
    exit 1
  fi
  check_widgets
}

main "$@"
