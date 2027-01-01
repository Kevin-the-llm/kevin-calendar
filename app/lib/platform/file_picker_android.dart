// Android's side of file_picker.dart.
import 'package:flutter/services.dart';

import '../data/calendar_file.dart';
import 'channel.dart';
import 'file_picker.dart';

FilePicker createFilePicker() => AndroidFilePicker();

class AndroidFilePicker implements FilePicker {
  @override
  Future<CalendarFile?> choose() async {
    try {
      final answer = await platformChannel.invokeMapMethod<String, Object?>('chooseFile');
      return answer == null ? null : readAndroidFile(answer);
    } on PlatformException {
      throw const FileNotReadable();
    }
  }

  /// Many apps don't know the type of a calendar file, so [choose] offers all.
  @override
  Future<CalendarFile?> chooseAny() => choose();

  @override
  Future<SaveOutcome> save(CalendarFile file) async {
    try {
      final isSaved = await platformChannel.invokeMethod<bool>('saveFile', {
        'name': file.name,
        'bytes': file.bytes,
      });
      return isSaved == true ? SaveOutcome.saved : SaveOutcome.cancelled;
    } on PlatformException {
      return SaveOutcome.failed;
    }
  }
}

/// Reads a file that the Android side sends.
CalendarFile readAndroidFile(Map<Object?, Object?> answer) =>
    CalendarFile(answer['name']! as String, answer['bytes']! as Uint8List);
