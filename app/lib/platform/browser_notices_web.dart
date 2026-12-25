import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

/// Shows a notice of the browser. Returns false when the person didn't allow it.
bool showBrowserNotice(String title, String text, String key) {
  if (browserNoticePermission != 'granted') return false;
  try {
    // The tag keeps two open pages from showing the same one twice.
    final notice = web.Notification(title, web.NotificationOptions(body: text, tag: key));
    notice.onclick = ((web.Event _) => web.window.focus()).toJS;
    return true;
  } catch (_) {
    // Chrome on Android has the class, but only lets service workers use it.
    return false;
  }
}

/// "granted", "denied" or "default", as the browser says it.
String get browserNoticePermission => _hasNotices ? web.Notification.permission : 'denied';

/// Safari on an iPhone has none until the page is on the home screen.
bool get _hasNotices => globalContext.has('Notification');

/// Shows the browser's question. It only comes after a click.
Future<void> askForBrowserNotices() async {
  if (!_hasNotices) return;
  await web.Notification.requestPermission().toDart;
}
