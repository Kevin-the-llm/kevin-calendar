// Repeat rules, and the demo's own expansion of them against the examples that
// the server's tests use too.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/days.dart';
import 'package:kevincalendar/data/demo_repeats.dart';
import 'package:kevincalendar/data/repeat_rule.dart';
import 'package:kevincalendar/ui/repeat_picker.dart';
import 'package:kevincalendar/ui/repeat_words.dart';

String _words(String rule, DateTime start) => repeatWords(rule, start);

String _moved(String rule, DateTime from, DateTime to) =>
    RepeatRule.read(rule)!.movedWith(from, to).write();

void main() {
  final examples = jsonDecode(File('../shared/fixtures/repeats.json').readAsStringSync()) as List;
  for (final example in examples.cast<Map<String, Object?>>()) {
    test('the demo lists ${example['name']}', () {
      final start = readDayOrClockTime(example['start']! as String);
      final rule = RepeatRule.read(example['rrule']! as String)!;
      final lastDay = readDayOrClockTime(example['until']! as String);
      final expected = [
        for (final time in example['occurrences']! as List) readDayOrClockTime(time as String),
      ];

      expect(listDemoOccurrences(rule, start, lastDay), expected);
    });

    test('a rule stays the same when it is read and written: ${example['name']}', () {
      final rule = RepeatRule.read(example['rrule']! as String)!;
      final writtenRule = RepeatRule.read(rule.write())!;

      expect(writtenRule.write(), rule.write());
      expect(writtenRule.weekdays, rule.weekdays);
    });
  }

  test('a rule that the editor can not show is not read', () {
    expect(RepeatRule.read('FREQ=HOURLY'), isNull);
    expect(RepeatRule.read('FREQ=MONTHLY;BYDAY=MO,TU;BYSETPOS=1'), isNull);
    expect(RepeatRule.read('FREQ=YEARLY;BYMONTHDAY=4'), isNull);
    expect(RepeatRule.read('FREQ=MONTHLY;BYDAY=MO'), isNull);
  });

  test('a rule follows its event to another day', () {
    final friday = DateTime.utc(2026, 12, 25);
    final thursday = DateTime.utc(2026, 12, 31);

    expect(_moved('FREQ=WEEKLY;BYDAY=FR', friday, thursday), 'FREQ=WEEKLY;BYDAY=TH');
    expect(_moved('FREQ=MONTHLY;BYMONTHDAY=25', friday, thursday), 'FREQ=MONTHLY;BYMONTHDAY=31');
    expect(_moved('FREQ=MONTHLY;BYDAY=-1FR', friday, thursday), 'FREQ=MONTHLY;BYDAY=-1TH');
    expect(_moved('FREQ=DAILY;COUNT=3', friday, thursday), 'FREQ=DAILY;COUNT=3');
  });

  test('a rule in words', () {
    final friday = DateTime.utc(2026, 12, 25);

    expect(_words('FREQ=DAILY;INTERVAL=2;COUNT=5', friday), 'Every 2 days, 5 times');
    expect(
      _words('FREQ=WEEKLY;BYDAY=MO,WE,FR', friday),
      'Every week on Monday, Wednesday and Friday',
    );
    expect(_words('FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR', friday), 'Every weekday');
    expect(_words('FREQ=MONTHLY;BYDAY=-1FR', friday), 'Every month on the last Friday');
    expect(
      _words('FREQ=YEARLY;UNTIL=20300131', friday),
      startsWith('Every year on 25 December, until 31'),
    );
    expect(_words('FREQ=HOURLY', friday), 'Repeats by a rule from another calendar');
  });

  test('the common rules fit the day', () {
    final words = [
      for (final rule in listCommonRules(DateTime.utc(2026, 12, 31)))
        repeatWords(rule.write(), DateTime.utc(2026, 12, 31)),
    ];

    expect(words, [
      'Every day',
      'Every week on Thursday',
      'Every weekday',
      'Every month on day 31',
      'Every month on the last day',
      'Every month on the last Thursday',
      'Every year on 31 December',
    ]);
  });
}
