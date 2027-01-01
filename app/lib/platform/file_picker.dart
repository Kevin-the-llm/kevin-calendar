// Choosing a file, and saving one: by Android (CalendarFiles.kt), or by the browser.
import '../data/calendar_file.dart';
import 'file_picker_android.dart'
    if (dart.library.js_interop) 'file_picker_web.dart'
    as platform_build;

/// How saving a file ended.
enum SaveOutcome { saved, cancelled, failed }

/// The person chose a file that can't be read, or that is too large.
class FileNotReadable implements Exception {
  const FileNotReadable();
}

/// The most that home takes.
const mostFileBytes = 10 * 1024 * 1024;

abstract class FilePicker {
  /// Lets the person choose a calendar file. Null when they go back. Throws
  /// [FileNotReadable].
  Future<CalendarFile?> choose();

  /// The same for a file of any kind.
  Future<CalendarFile?> chooseAny();

  /// Saves the file where the person wants it, or where the browser does.
  Future<SaveOutcome> save(CalendarFile file);
}

/// This build's way. Tests put another one here.
FilePicker filePicker = platform_build.createFilePicker();
