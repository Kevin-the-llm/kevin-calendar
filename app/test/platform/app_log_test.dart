// The app's log: what it keeps, and what it leaves out.
import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/app_log.dart';
import 'package:kevincalendar/data/sealed_box.dart';
import 'package:kevincalendar/platform/crashes.dart';

void main() {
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
    await noteCrash(log, 'dart', StateError('No element'), StackTrace.fromString('#0 a\n\n#1 b'));

    final nextLog = AppLog();
    await nextLog.keepIn(box);

    expect(nextLog.hasNewCrash, isTrue);
    expect(nextLog.lines, hasLength(4));
    expect(nextLog.lines[1], contains('crash where=dart kind=StateError Bad state: No element'));
    await nextLog.forgetCrash();
    final lastLog = AppLog();
    await lastLog.keepIn(box);
    expect(lastLog.hasNewCrash, isFalse);
  });

  test('the words of an exception are left out', () async {
    final log = AppLog();
    await noteCrash(log, 'dart', const FormatException('Not a time', 'Dinner with Sam'), null);

    expect(log.lines.single, endsWith('kind=FormatException'));
  });

  test('a file that can not be read is no reason to stop', () async {
    final box = MemorySealedBox()..files['app-log'] = 'not JSON';
    final log = AppLog();
    await log.keepIn(box);

    expect(log.lines, isEmpty);
  });
}
