// Taking calendars out, as files that other calendar apps can read.
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../data/calendar_file.dart';
import '../platform/file_picker.dart';
import 'widgets.dart';

/// Gets a file from home with [download] and saves it.
Future<void> exportFile(BuildContext context, Future<CalendarFile> Function() download) async {
  final file = await callHome(context, download);
  if (file == null) return;
  final outcome = await filePicker.save(file);
  if (!context.mounted) return;
  switch (outcome) {
    case SaveOutcome.saved:
      showMessage(context, kIsWeb ? 'Your browser saves ${file.name}' : 'Saved ${file.name}');
    case SaveOutcome.cancelled:
      break;
    case SaveOutcome.failed:
      showMessage(context, "The file can't be saved there. Try another place.");
  }
}
