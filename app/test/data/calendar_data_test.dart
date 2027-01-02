import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/calendar_data.dart';
import 'package:kevincalendar/data/fake_calendar_api.dart';
import 'package:kevincalendar/data/models.dart';
import 'package:kevincalendar/data/zone_clock.dart';

import 'recording_api.dart';

/// A Friday at noon.
DateTime _now() => DateTime(2026, 12, 25, 12);

final _today = DateTime.utc(2026, 12, 25);
final _tomorrow = DateTime.utc(2026, 12, 26);

void main() {
  late FakeCalendarApi api;
  late CalendarData data;

  setUp(() async {
    api = FakeCalendarApi(now: _now);
    data = CalendarData(api, onSignInNeeded: () {}, now: _now);
    await data.start();
    await data.show(_today, _tomorrow);
  });

  List<String> titlesToday() => [
    for (final entry in data.entriesBetween(_today, _tomorrow)) entry.title,
  ];

  test('a day has its events, the earliest first', () {
    expect(titlesToday(), ['Call Grandma', 'Walk']);
  });

  test('times are on the clock of the zone', () {
    final walk = data.entriesBetween(_today, _tomorrow).last;

    expect(walk.start, DateTime.utc(2026, 12, 25, 14));
    expect(data.clockNow, DateTime.utc(2026, 12, 25, 12));
  });

  test('a link finds a whole day by its midnight', () {
    final days = data.entriesBetween(_today, DateTime.utc(2026, 12, 28));
    final away = days.firstWhere((entry) => entry.title == 'Sam is away').instance;

    final entry = data.findEntry(away.eventId, DateTime.utc(2026, 12, 26, 6));

    expect(entry?.title, 'Sam is away');
  });

  test('a link finds the right day of a whole day that repeats', () async {
    const binDay = Event(
      id: 'bin-day',
      calendarId: 'c_work',
      allDay: true,
      start: '2026-12-06',
      end: '2026-12-07',
      title: 'Bin day',
      rrule: 'FREQ=WEEKLY;COUNT=4',
    );
    await api.createEvent(binDay, key: 'bin-day');
    await data.refresh();

    final entry = data.findEntry('bin-day', DateTime.utc(2026, 12, 20, 6));

    expect(entry?.start, DateTime.utc(2026, 12, 20));
    expect(data.findEntry('bin-day', DateTime.utc(2026, 12, 22, 6)), isNull);
  });

  test('a link finds an event by its time, and nothing for an unknown one', () {
    final walk = data.entriesBetween(_today, _tomorrow).last.instance;

    expect(data.findEntry(walk.eventId, walk.start)?.title, 'Walk');
    expect(data.findEntry('unknown', walk.start), isNull);
  });

  test('a hidden calendar takes its events away', () async {
    final family = data.calendars.firstWhere((calendar) => calendar.name == 'Family');

    await data.setShown(family, false);

    expect(titlesToday(), ['Walk']);
  });

  test('an event over a new year is there once', () async {
    final firstDay = DateTime.utc(2026, 12, 1), dayAfter = DateTime.utc(2027, 2, 1);
    await data.show(firstDay, dayAfter);

    final keys = {
      for (final entry in data.entriesBetween(firstDay, dayAfter))
        (entry.instance.eventId, entry.start),
    };

    expect(data.entriesBetween(firstDay, dayAfter), hasLength(keys.length));
  });

  test('after a first load without home, another day tries everything again', () async {
    api.isAway = true;
    final lateData = CalendarData(api, onSignInNeeded: () {}, now: _now);
    await lateData.start();
    await lateData.show(_today, _tomorrow);
    expect(lateData.cantReachHome, isTrue);

    api.isAway = false;
    await lateData.show(_tomorrow, DateTime.utc(2026, 12, 27));
    expect(lateData.cantReachHome, isFalse);
    expect(lateData.calendars, isNotEmpty);
  });

  test('away from home it keeps what it has and says so', () async {
    api.isAway = true;
    await data.refresh();
    expect(data.cantReachHome, isTrue);
    expect(titlesToday(), ['Call Grandma', 'Walk']);

    api.isAway = false;
    await data.start();
    expect(data.cantReachHome, isFalse);
  });

  test('the clock follows the offset changes', () {
    final paris = ZoneClock([
      ZoneOffset(from: DateTime.utc(2026), minutes: 60),
      ZoneOffset(from: DateTime.utc(2026, 3, 29, 1), minutes: 120),
    ]);

    expect(paris.clockTimeAt(DateTime.utc(2026, 3, 29, 0, 59)), DateTime.utc(2026, 3, 29, 1, 59));
    expect(paris.clockTimeAt(DateTime.utc(2026, 3, 29, 1)), DateTime.utc(2026, 3, 29, 3));
  });

  test('a clock time is a moment, also when the clocks change', () {
    final paris = ZoneClock([
      ZoneOffset(from: DateTime.utc(2026), minutes: 60),
      ZoneOffset(from: DateTime.utc(2026, 3, 29, 1), minutes: 120),
      ZoneOffset(from: DateTime.utc(2026, 10, 25, 1), minutes: 60),
    ]);

    expect(paris.momentAt(DateTime.utc(2026, 1, 5, 9)), DateTime.utc(2026, 1, 5, 8));
    expect(paris.momentAt(DateTime.utc(2026, 7, 5, 9)), DateTime.utc(2026, 7, 5, 7));
    // Skipped in spring, and there twice in autumn.
    expect(paris.momentAt(DateTime.utc(2026, 3, 29, 2, 30)), DateTime.utc(2026, 3, 29, 1, 30));
    expect(paris.momentAt(DateTime.utc(2026, 10, 25, 2, 30)), DateTime.utc(2026, 10, 25, 0, 30));
  });

  test('the offset of the clock is exact while the time goes on', () async {
    var now = christmasNoon();
    DateTime tick() => now = now.add(const Duration(microseconds: 1));
    final data = CalendarData(RecordingApi(), onSignInNeeded: () {}, now: tick);
    addTearDown(data.dispose);
    await data.start();

    expect(data.zoneOffsetNow, christmasNoon().timeZoneOffset);
  });
}
