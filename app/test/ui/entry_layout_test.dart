import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/calendar_data.dart';
import 'package:kevincalendar/data/days.dart';
import 'package:kevincalendar/data/models.dart';
import 'package:kevincalendar/ui/entry_layout.dart';

const _calendar = Calendar(id: 'c', name: 'Personal', colour: 'indigo');
final _day = DateTime.utc(2026, 12, 25);

CalendarEntry _entry(DateTime start, DateTime end, {bool allDay = false}) => CalendarEntry(
  instance: Instance(
    eventId: 'e',
    calendarId: 'c',
    title: '',
    allDay: allDay,
    start: start,
    end: end,
  ),
  calendar: _calendar,
  start: start,
  end: end,
);

CalendarEntry _timed(int startHour, int endHour) =>
    _entry(_day.add(Duration(hours: startHour)), _day.add(Duration(hours: endHour)));

CalendarEntry _allDay(int firstDay, int dayCount) =>
    _entry(addDays(_day, firstDay), addDays(_day, firstDay + dayCount), allDay: true);

/// The lane and the number of lanes of each entry.
List<(int, int)> _lanes(List<CalendarEntry> entries) => [
  for (final placed in placeInDay(_day, entries)) (placed.lane, placed.laneCount),
];

void main() {
  test('entries one after the other have the whole width', () {
    expect(_lanes([_timed(9, 10), _timed(10, 11)]), [(0, 1), (0, 1)]);
  });

  test('entries at the same time share the width', () {
    expect(_lanes([_timed(9, 11), _timed(10, 12)]), [(0, 2), (1, 2)]);
  });

  test('a lane that is free again is used again', () {
    final entries = [_timed(9, 12), _timed(9, 10), _timed(10, 11)];

    expect(_lanes(entries), [(0, 2), (1, 2), (1, 2)]);
  });

  test('an entry past midnight is cut at both days', () {
    final party = _timed(22, 26);

    final onFirstDay = placeInDay(_day, [party]).single;
    final onSecondDay = placeInDay(addDays(_day, 1), [party]).single;

    expect((onFirstDay.start.inHours, onFirstDay.end.inHours), (22, 24));
    expect((onSecondDay.start.inHours, onSecondDay.end.inHours), (0, 2));
  });

  test('an entry without a length is long enough to read', () {
    final placed = placeInDay(_day, [_timed(9, 9)]).single;

    expect(placed.end, greaterThan(placed.start));
  });

  test('bars take the first row that is free', () {
    final days = [for (var column = 0; column < 7; column++) addDays(_day, column)];

    final bars = placeBars(days, [_allDay(-2, 4), _allDay(1, 1), _allDay(2, 9)]);

    expect(
      [for (final bar in bars) (bar.firstColumn, bar.columnAfter, bar.row)],
      [(0, 2, 0), (1, 2, 1), (2, 7, 0)],
    );
  });

  test('in a week the short entries fill the rows that long ones leave', () {
    final days = [for (var column = 0; column < 7; column++) addDays(_day, column)];
    final dinner = _timed(19, 20);

    final bars = placeInWeek(days, [dinner, _allDay(3, 2), _allDay(0, 1)]);

    expect(
      [for (final bar in bars) (bar.firstColumn, bar.columnAfter, bar.row)],
      [(3, 5, 0), (0, 1, 0), (0, 1, 1)],
    );
  });
}
