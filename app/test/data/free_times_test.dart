import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/free_times.dart';
import 'package:kevincalendar/data/guests.dart';

final _monday = DateTime.utc(2027, 1, 4);

DateTime _at(int day, int hour, [int minute = 0]) => DateTime.utc(2027, 1, day, hour, minute);

List<DateTime> _suggest(List<BusyTime> busyTimes, {DateTime? now, int dayCount = 2}) =>
    suggestStarts(
      firstDay: _monday,
      dayCount: dayCount,
      wanted: _at(4, 10),
      length: const Duration(hours: 1),
      now: now ?? _at(1, 0),
      busyTimes: busyTimes,
    );

void main() {
  test('a free time is kept on each day', () {
    expect(_suggest([]), [_at(4, 10), _at(5, 10)]);
  });

  test('the nearest free time comes instead of a busy one', () {
    final starts = _suggest([BusyTime(_at(4, 9, 30), _at(4, 12))]);

    expect(starts, [_at(4, 8, 30), _at(5, 10)]);
  });

  test('a day without room is left out', () {
    expect(_suggest([BusyTime(_at(4, 0), _at(5, 0))]), [_at(5, 10)]);
  });

  test('nothing is suggested in the past', () {
    expect(_suggest([], now: _at(4, 15)), [_at(4, 15, 30), _at(5, 10)]);
  });

  test('there are only a few', () {
    expect(_suggest([], dayCount: 14), hasLength(4));
  });

  test('something right after is no conflict', () {
    final busyTimes = [BusyTime(_at(4, 11), _at(4, 12))];

    expect(isFree(_at(4, 10), const Duration(hours: 1), busyTimes), isTrue);
    expect(isFree(_at(4, 10, 30), const Duration(hours: 1), busyTimes), isFalse);
  });
}
