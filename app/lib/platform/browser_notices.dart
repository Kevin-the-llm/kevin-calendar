// The browser's own notifications. Nothing goes through a push service: they
// only come while a page of the calendar is open.
export 'browser_notices_none.dart' if (dart.library.js_interop) 'browser_notices_web.dart';
