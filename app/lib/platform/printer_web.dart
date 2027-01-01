// The browser's side of printer.dart: a hidden frame with its own print window.
import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'printer.dart';

Printer createPrinter() => WebPrinter();

class WebPrinter implements Printer {
  web.HTMLIFrameElement? _frame;

  @override
  Future<bool> printPage(String html, {required String title, required bool isWide}) async {
    // The last frame stays until now: some browsers still read it while they print.
    _frame?.remove();
    final frame = web.HTMLIFrameElement()
      ..srcdoc = html.toJS
      ..title = title
      ..ariaHidden = 'true';
    // Not "display: none", because Firefox prints nothing of such a frame.
    frame.style
      ..position = 'fixed'
      ..width = '0'
      ..height = '0'
      ..border = '0';
    _frame = frame;
    final loaded = Completer<void>();
    frame.onload = ((web.Event _) {
      if (!loaded.isCompleted) loaded.complete();
    }).toJS;
    web.document.body!.append(frame);
    await loaded.future;
    final page = frame.contentWindow;
    if (page == null) return false;
    // Never focuses the frame: the calendar's keys would stop working.
    page.print();
    return true;
  }
}
