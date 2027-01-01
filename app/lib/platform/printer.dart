// Printing a page: by Android (PagePrinter.kt), or by the browser.
import 'printer_android.dart' if (dart.library.js_interop) 'printer_web.dart' as platform_build;

abstract class Printer {
  /// Opens the print window for a page of HTML. False when there is none.
  Future<bool> printPage(String html, {required String title, required bool isWide});
}

/// This build's way. Tests put another one here.
Printer printer = platform_build.createPrinter();
