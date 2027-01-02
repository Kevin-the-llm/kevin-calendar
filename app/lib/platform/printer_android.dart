// Android's side of printer.dart.
import 'package:flutter/services.dart';

import 'channel.dart';
import 'printer.dart';

Printer createPrinter() => AndroidPrinter();

class AndroidPrinter implements Printer {
  @override
  Future<bool> printPage(String html, {required String title, required bool isWide}) async {
    try {
      final isOpen = await platformChannel.invokeMethod<bool>('printPage', {
        'html': html,
        'title': title,
        'isWide': isWide,
      });
      return isOpen ?? false;
    } on PlatformException {
      return false;
    }
  }
}
