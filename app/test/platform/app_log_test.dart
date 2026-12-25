// The app's log: what it keeps, and what it leaves out.
import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/app_log.dart';
import 'package:kevincalendar/data/sealed_box.dart';
import 'package:kevincalendar/platform/channel.dart';
import 'package:kevincalendar/platform/crashes.dart';

/// Makes Android answer with [notes] about its crashes.
void _answerWithCrashNotes(List<String> notes) {
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(platformChannel, (call) async => notes);
  addTearDown(() => messenger.setMockMethodCallHandler(platformChannel, null));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('addresses and tokens are left out', () {
    const line = 'to dana@example.com at https://home.example.com/x with Bearer abc.def\nnext';

    expect(cleanLogLine(line), 'to [email] at [link] with Bearer [token] next');
    expect(cleanLogLine('x' * 400), hasLength(301));
  });

  test('a stack keeps its file names', () {
    const line = '#0 EventDetails.build (package:kevincalendar/ui/event_details.dart:171:7)';

    expect(cleanLogLine(line), line);
  });

  test('only the newest lines are kept', () {
    final log = AppLog();
    for (var number = 0; number <= AppLog.mostLines; number++) {
      log.add('line', {'number': number});
    }

    expect(log.lines, hasLength(AppLog.mostLines));
    expect(log.lines.first, endsWith('line number=1'));
  });

  test('a crash and the lines before it are there at the next start', () async {
    final box = MemorySealedBox();
    final log = AppLog();
    await log.keepIn(box);
    log.add('started');
    _answerWithCrashNotes(['java.lang.IllegalStateException\n\n  at a\n  at b']);
    await takeAndroidCrashes(log);

    final nextLog = AppLog();
    await nextLog.keepIn(box);

    expect(nextLog.hasNewCrash, isTrue);
    expect(nextLog.lines, hasLength(4));
    expect(nextLog.lines[1], endsWith('crash where=android kind=java.lang.IllegalStateException'));
    await nextLog.forgetCrash();
    final lastLog = AppLog();
    await lastLog.keepIn(box);
    expect(lastLog.hasNewCrash, isFalse);
  });

  test('an error that did not stop the app is no crash', () async {
    final box = MemorySealedBox();
    final log = AppLog();
    await log.keepIn(box);
    await noteError(log, 'dart', StateError('No element'), StackTrace.fromString('#0 a\n\n#1 b'));

    final nextLog = AppLog();
    await nextLog.keepIn(box);

    expect(nextLog.hasNewCrash, isFalse);
    expect(nextLog.lines, hasLength(3));
    expect(nextLog.lines.first, endsWith('error where=dart kind=StateError Bad state: No element'));
  });

  test('an empty note of Android is no reason to stop', () async {
    final log = AppLog();
    _answerWithCrashNotes(['', 'not responding']);
    await takeAndroidCrashes(log);

    expect(log.lines.single, endsWith('crash where=android kind=not responding'));
  });

  test('the words of an exception are left out', () async {
    final log = AppLog();
    await noteError(log, 'dart', const FormatException('Not a time', 'Dinner with Sam'), null);

    expect(log.lines.single, endsWith('kind=FormatException'));
  });

  test('a file that can not be read is no reason to stop', () async {
    final box = MemorySealedBox()..files['app-log'] = 'not JSON';
    final log = AppLog();
    await log.keepIn(box);

    expect(log.lines, isEmpty);
  });
}
