// The phone's side of file_picker.dart: CalendarFiles.kt and CalendarFiles.swift.
import 'package:flutter/services.dart';

import '../data/calendar_file.dart';
import 'channel.dart';
import 'file_picker.dart';

FilePicker createFilePicker() => PhoneFilePicker();

class PhoneFilePicker implements FilePicker {
  @override
  Future<CalendarFile?> choose() async {
    try {
      final answer = await platformChannel.invokeMapMethod<String, Object?>('chooseFile');
      return answer == null ? null : readPhoneFile(answer);
    } on PlatformException {
      throw const FileNotReadable();
    }
  }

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

/// Reads a file that the phone sends.
CalendarFile readPhoneFile(Map<Object?, Object?> answer) =>
    CalendarFile(answer['name']! as String, answer['bytes']! as Uint8List);
