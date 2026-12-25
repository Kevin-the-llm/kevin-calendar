/// Not in a browser, so there are no notices.
bool showBrowserNotice(String title, String text, String key) => false;

/// "granted", "denied" or "default", as the browser says it.
String get browserNoticePermission => 'denied';

Future<void> askForBrowserNotices() async {}
