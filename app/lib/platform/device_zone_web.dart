// The browser's side of device_zone.dart.
import 'dart:js_interop';

import 'package:web/web.dart' as web;

const _declinedKey = 'declined.time_zone';

@JS('Intl.DateTimeFormat')
extension type _DateTimeFormat._(JSObject _) implements JSObject {
  external factory _DateTimeFormat();
  external _FormatOptions resolvedOptions();
}

extension type _FormatOptions._(JSObject _) implements JSObject {
  external String? get timeZone;
}

String? readZoneName() => _DateTimeFormat().resolvedOptions().timeZone;

String? readDeclinedZone() {
  try {
    return web.window.localStorage.getItem(_declinedKey);
  } catch (_) {
    // A browser can be set to keep nothing.
    return null;
  }
}

void writeDeclinedZone(String? name) {
  try {
    if (name == null) {
      web.window.localStorage.removeItem(_declinedKey);
    } else {
      web.window.localStorage.setItem(_declinedKey, name);
    }
  } catch (_) {
    // Then it asks again the next time.
  }
}
