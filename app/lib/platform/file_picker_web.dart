// The browser's side of file_picker.dart: its own file window, and a download.
import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import '../data/calendar_file.dart';
import 'file_picker.dart';

FilePicker createFilePicker() => WebFilePicker();

class WebFilePicker implements FilePicker {
  @override
  Future<CalendarFile?> choose() => _choose('.ics,.zip,text/calendar,application/zip');

  @override
  Future<CalendarFile?> chooseAny() => _choose('');

  /// [accepted] are the types to offer. Empty offers all.
  Future<CalendarFile?> _choose(String accepted) async {
    final input = web.HTMLInputElement()
      ..type = 'file'
      ..accept = accepted;
    final chosen = Completer<web.File?>();
    input.onchange = ((web.Event _) => chosen.complete(input.files?.item(0))).toJS;
    input.oncancel = ((web.Event _) => chosen.complete(null)).toJS;
    input.click();
    final file = await chosen.future;
    if (file == null) return null;
    if (file.size > mostFileBytes) throw const FileNotReadable();
    try {
      final bytes = await file.arrayBuffer().toDart;
      return CalendarFile(file.name, bytes.toDart.asUint8List());
    } catch (_) {
      throw const FileNotReadable();
    }
  }

  @override
  Future<SaveOutcome> save(CalendarFile file) async {
    // Always "some bytes", so that the browser saves it and doesn't show it.
    final blob = web.Blob(
      [file.bytes.toJS].toJS,
      web.BlobPropertyBag(type: 'application/octet-stream'),
    );
    final address = web.URL.createObjectURL(blob);
    web.HTMLAnchorElement()
      ..href = address
      ..download = file.name
      ..click();
    // Safari starts the download a little later.
    Timer(const Duration(minutes: 1), () => web.URL.revokeObjectURL(address));
    return SaveOutcome.saved;
  }
}
