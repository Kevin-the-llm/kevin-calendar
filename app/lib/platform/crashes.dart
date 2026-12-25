// Errors that nothing in the app caught go into its log, with where they
// happened. CrashNotes.kt writes down Android's own crashes, for the next start.
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../data/app_log.dart';
import 'channel.dart';

/// The top of a stack says where it broke. The rest is mostly Flutter's own.
const _mostStackLines = 30;

/// Writes down each uncaught error from now on.
void catchErrors() {
  final showError = FlutterError.onError;
  FlutterError.onError = (details) {
    noteError(AppLog.instance, 'flutter', details.exception, details.stack);
    showError?.call(details);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    noteError(AppLog.instance, 'dart', error, stack);
    // Flutter still prints it.
    return false;
  };
}

Future<void> noteError(AppLog log, String where, Object error, StackTrace? stack) =>
    log.addError(where, _describe(error), topOfStack('${stack ?? ''}'));

/// An exception can hold what the app was reading, like the title of an event. The
/// words of an error in the code itself are Dart's or ours.
String _describe(Object error) {
  final kind = '${error.runtimeType}';
  return error is Error || error is FlutterError ? '$kind $error' : kind;
}

/// Returns the first lines of a stack that aren't empty.
List<String> topOfStack(String stack) {
  final lines = stack.split('\n').where((line) => line.trim().isNotEmpty);
  return lines.take(_mostStackLines).toList();
}

/// Puts what Android wrote down since the last start in the log.
Future<void> takeAndroidCrashes(AppLog log) async {
  final List<String>? notes;
  try {
    notes = await platformChannel.invokeListMethod<String>('takeCrashNotes');
  } on PlatformException {
    return;
  }
  for (final note in notes ?? const <String>[]) {
    final lines = topOfStack(note);
    // Empty when the phone was too full to write it down.
    if (lines.isEmpty) continue;
    await log.addCrash('android', lines.first, lines.skip(1));
  }
}
