import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/calendar_api.dart';
import 'package:kevincalendar/data/event_draft.dart';
import 'package:kevincalendar/data/fake_calendar_api.dart';
import 'package:kevincalendar/data/models.dart';

import 'recording_api.dart';

/// Every day from Christmas on.
Event _plants(String id) => Event(
  id: id,
  calendarId: 'c_personal',
  title: 'Water plants',
  allDay: true,
  start: '2026-12-25',
  end: '2026-12-26',
  rrule: 'FREQ=DAILY',
);

void main() {
  late FakeCalendarApi api;
  late Event series;

  setUp(() async {
    api = FakeCalendarApi(now: christmasNoon);
    series = await api.createEvent(_plants(newEventId()), key: 'new');
  });

  test('one deleted occurrence is named by its start', () async {
    const scope = EventScope(RepeatScope.one, '2026-12-27');
    await api.deleteEvent(series.id, scope: scope, key: 'delete');

    final deleted = (await api.trash()).single;
    expect((deleted.recurrenceId, deleted.isWholeSeries), ('2026-12-27', false));

    await api.restoreEvent(series.id, recurrenceId: deleted.recurrenceId, key: 'restore');
    expect(await api.trash(), isEmpty);
  });

  test('a deleted series is one thing in the trash', () async {
    const one = EventScope(RepeatScope.one, '2026-12-27');
    const all = EventScope(RepeatScope.all, '2026-12-25');
    await api.deleteEvent(series.id, scope: one, key: 'one');
    await api.deleteEvent(series.id, scope: all, key: 'all');

    final deleted = (await api.trash()).single;
    expect((deleted.recurrenceId, deleted.isWholeSeries), (null, true));
  });
}
