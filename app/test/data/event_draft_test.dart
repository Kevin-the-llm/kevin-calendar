import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/days.dart';
import 'package:kevincalendar/data/event_draft.dart';
import 'package:kevincalendar/data/models.dart';

const _lunch = Event(
  id: 'lunch',
  calendarId: 'c_family',
  allDay: false,
  start: '2026-12-26T12:30',
  end: '2026-12-26T14:30',
  timeZone: 'Europe/Paris',
  title: 'Lunch',
);

const _trip = Event(
  id: 'trip',
  calendarId: 'c_family',
  allDay: true,
  start: '2026-12-29',
  end: '2026-12-31',
  title: 'Trip',
);

EventDraft _draftOf(Event event) => EventDraft.of(event, ownTimeZone: 'Europe/Paris');

void main() {
  test('a draft that is not changed has no changes', () {
    expect(_draftOf(_lunch).changesFrom(_lunch), isEmpty);
    expect(_draftOf(_trip).changesFrom(_trip), isEmpty);
  });

  // The end of an event from 11 pm on the 25th, and the day after its last day.
  const dayAfterEachEnd = {
    '2026-12-25T23:30': '2026-12-26',
    '2026-12-26T00:00': '2026-12-26',
    '2026-12-26T01:00': '2026-12-26',
    '2026-12-27T00:00': '2026-12-27',
    '2026-12-27T01:00': '2026-12-28',
  };
  for (final MapEntry(key: end, value: dayAfter) in dayAfterEachEnd.entries) {
    test('an event until $end becomes all-day, and back', () {
      final draft = EventDraft(
        calendarId: 'c_family',
        start: DateTime.utc(2026, 12, 25, 23),
        end: readDayOrClockTime(end),
        timeZone: 'Europe/Paris',
      );

      draft.setAllDay(true);
      expect(draft.toEvent('party').start, '2026-12-25');
      expect(draft.toEvent('party').end, dayAfter);

      draft.setAllDay(false);
      expect(draft.toEvent('party').start, '2026-12-25T23:00');
      expect(draft.toEvent('party').end, end);
    });
  }

  test('reminders only count as changed when they are', () {
    final reminded = Event.fromJson({
      ..._lunch.toJson(),
      'reminders': [10, 60],
    });
    expect(_draftOf(reminded).changesFrom(reminded), isEmpty);

    final draft = _draftOf(reminded)..title = 'Brunch';
    expect(draft.changesFrom(reminded), {'title': 'Brunch'});

    draft.reminders = [10];
    expect(draft.changesFrom(reminded), {
      'title': 'Brunch',
      'reminders': [10],
    });
  });

  test('a new title leaves the rule and the series of an event alone', () {
    const standup = Event(
      id: 'standup',
      calendarId: 'c_work',
      allDay: false,
      start: '2026-12-28T09:00',
      end: '2026-12-28T09:15',
      timeZone: 'Europe/Paris',
      title: 'Standup',
      rrule: 'FREQ=WEEKLY;BYDAY=MO',
      seriesId: 'older-standup',
      recurrenceId: '2026-12-28T09:00',
    );
    final draft = _draftOf(standup)..title = 'Morning call';

    expect(draft.changesFrom(standup), {'title': 'Morning call'});
  });

  test('a rule moves along with the start, and back again', () {
    final standup = Event.fromJson({
      ..._lunch.toJson(),
      'start': '2026-12-28T10:00',
      'end': '2026-12-28T10:15',
      'rrule': 'FREQ=WEEKLY;BYDAY=MO,TU',
    });
    final draft = _draftOf(standup)..moveStart(DateTime.utc(2026, 12, 30, 10));
    expect(draft.rrule, 'FREQ=WEEKLY;BYDAY=TU,WE');
    expect(draft.picksOtherRuleThan(standup), isFalse);

    draft.moveStart(DateTime.utc(2026, 12, 29, 10));
    draft.moveStart(DateTime.utc(2026, 12, 28, 10));
    expect(draft.changesFrom(standup), isEmpty);

    draft.rrule = 'FREQ=DAILY';
    expect(draft.picksOtherRuleThan(standup), isTrue);
  });

  for (final (rule, fits) in [
    ('FREQ=WEEKLY;BYDAY=SA', true),
    ('FREQ=WEEKLY;BYDAY=WE,SA', false),
    ('FREQ=MONTHLY;BYDAY=4SA', false),
    ('FREQ=MONTHLY;BYMONTHDAY=26', true),
    ('FREQ=YEARLY', true),
  ]) {
    test('moving all of $rule ${fits ? 'works' : 'gives wrong days'}', () {
      final event = Event.fromJson({..._lunch.toJson(), 'rrule': rule});
      final draft = _draftOf(event);
      expect(draft.fitsWholeSeries(event), isTrue);

      draft.moveStart(addDays(draft.start, 1));
      expect(draft.fitsWholeSeries(event), fits);
    });
  }

  test('all of a monthly series moves only where every month has the days', () {
    final lastDay = Event.fromJson({
      ..._lunch.toJson(),
      'start': '2027-04-30T12:30',
      'end': '2027-04-30T14:30',
      'rrule': 'FREQ=MONTHLY;BYMONTHDAY=-1',
    });
    for (final days in [-1, 1]) {
      final draft = _draftOf(lastDay)..moveStart(DateTime.utc(2027, 4, 30 + days, 12, 30));
      expect(draft.fitsWholeSeries(lastDay), isFalse);
    }
  });

  for (final (rule, fits) in [
    ('FREQ=YEARLY', false),
    ('FREQ=WEEKLY;BYDAY=SA', false),
    ('FREQ=DAILY;INTERVAL=2;COUNT=5', true),
    (null, true),
  ]) {
    test('a daily series ${fits ? 'can' : 'can not'} become $rule as a whole', () {
      final event = Event.fromJson({..._lunch.toJson(), 'rrule': 'FREQ=DAILY'});
      final draft = _draftOf(event)..rrule = rule;
      expect(draft.fitsWholeSeries(event), fits);
    });
  }

  test('one that was changed by itself before moves alone', () {
    final changed = Event.fromJson({
      ..._lunch.toJson(),
      'series_id': 'lunches',
      'recurrence_id': '2026-12-26T12:30',
    });
    final draft = _draftOf(changed)..title = 'Brunch';
    expect(draft.fitsRestOfSeries(changed), isTrue);
    expect(draft.fitsWholeSeries(changed), isTrue);

    draft.moveStart(addDays(draft.start, 1));
    expect(draft.fitsRestOfSeries(changed), isFalse);
    expect(draft.fitsWholeSeries(changed), isFalse);
  });

  test('moving the start keeps the length', () {
    final draft = _draftOf(_lunch)..moveStart(DateTime.utc(2026, 12, 27, 23));

    expect(draft.changesFrom(_lunch), {'start': '2026-12-27T23:00', 'end': '2026-12-28T01:00'});
  });

  test('an end time before the start is on the next day', () {
    final draft = _draftOf(_lunch)..setEndTime(const Duration(hours: 1));
    expect(draft.end, DateTime.utc(2026, 12, 27, 1));

    draft.setEndTime(const Duration(hours: 15));
    expect(draft.end, DateTime.utc(2026, 12, 26, 15));
  });

  test('the last day of an all-day event is the one a person means', () {
    final draft = _draftOf(_trip);
    expect(draft.end, DateTime.utc(2026, 12, 30));

    draft.setEndDay(DateTime.utc(2026, 12, 31));
    expect(draft.changesFrom(_trip), {'end': '2027-01-01'});
  });

  test('a timed event can become an all-day one and back', () {
    final draft = _draftOf(_lunch)..allDay = true;
    final allDay = draft.toEvent('lunch');
    expect((allDay.start, allDay.end, allDay.timeZone), ('2026-12-26', '2026-12-27', null));

    draft.setAllDay(false);
    expect(draft.changesFrom(_lunch), isEmpty);
  });

  test('an all-day event that gets times starts and ends on its days', () {
    final draft = _draftOf(_trip)
      ..allDay = false
      ..takeTimesFrom(DateTime.utc(2026, 12, 25, 10, 30), const Duration(hours: 1));

    final changes = draft.changesFrom(_trip);
    expect(changes['end'], '2026-12-30T11:30');
    expect(changes['start'], endsWith('T10:30'));
  });

  test('an end before the start is a problem', () {
    final draft = _draftOf(_lunch)..setEndDay(DateTime.utc(2026, 12, 25));

    expect(draft.problem, isNotNull);
  });

  test('new ids are random UUIDs', () {
    final uuid = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');

    expect(newEventId(), matches(uuid));
    expect(newEventId(), isNot(newEventId()));
  });
}
