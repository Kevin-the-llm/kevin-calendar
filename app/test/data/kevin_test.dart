// What Kevin says in the demo, and an event filled in with what he read.
import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/demo_kevin.dart';
import 'package:kevincalendar/data/event_draft.dart';
import 'package:kevincalendar/data/fake_calendar_api.dart';
import 'package:kevincalendar/data/kevin.dart';

/// A Saturday at 9:00 in the demo's zone, Paris.
final _saturdayMorning = DateTime.utc(2026, 12, 26, 8);

const _zone = 'Europe/Paris';

EventDraft _newDraft() => EventDraft(
  calendarId: 'c_personal',
  start: DateTime.utc(2026, 12, 26, 9, 30),
  end: DateTime.utc(2026, 12, 26, 10, 30),
  timeZone: _zone,
);

void main() {
  test('a draft takes what Kevin read', () {
    final draft = _newDraft()
      ..takeFrom(
        const KevinDraft(
          title: 'Dinner',
          allDay: false,
          start: '2027-01-01T19:00',
          end: '2027-01-01T20:00',
          rrule: 'FREQ=WEEKLY',
          location: "Luigi's",
        ),
      );

    final event = draft.toEvent('e1');
    expect((event.title, event.location, event.rrule), ('Dinner', "Luigi's", 'FREQ=WEEKLY'));
    expect((event.start, event.end), ('2027-01-01T19:00', '2027-01-01T20:00'));
    expect((event.calendarId, event.timeZone), ('c_personal', _zone));
  });

  test('a draft takes whole days that Kevin read', () {
    final draft = _newDraft()
      ..takeFrom(
        const KevinDraft(title: 'Trip', allDay: true, start: '2027-01-01', end: '2027-01-03'),
      );

    expect(draft.end, DateTime.utc(2027, 1, 2));
    final event = draft.toEvent('e1');
    expect((event.start, event.end), ('2027-01-01', '2027-01-03'));
  });

  test('the demo reads a dinner on the next Friday', () {
    for (final (today, friday) in [
      (DateTime.utc(2026, 12, 26), '2027-01-01'),
      (DateTime.utc(2026, 12, 31), '2027-01-01'),
      (DateTime.utc(2027, 1, 1), '2027-01-08'),
    ]) {
      final read = readDemoSentence('Dinner with Sam Friday 7pm', today);
      expect(read.start, '${friday}T19:00');
    }
  });

  test('the demo sums up the day and the week', () async {
    final api = FakeCalendarApi(now: () => _saturdayMorning);

    final day = await api.askKevin(sumUpMyDay, _zone);
    final week = await api.askKevin(sumUpMyWeek, _zone);

    expect(day.answer, contains('- Call Grandma, today at 11:00 am'));
    expect(day.answer, contains('- Walk, today at 2:00 pm'));
    expect(week.answer, contains('- Lunch, Sunday at 12:30 pm'));
    expect(week.sources.length, greaterThan(day.sources.length));
  });

  test('the demo finds two free hours', () async {
    final early = FakeCalendarApi(now: () => _saturdayMorning);
    final late = FakeCalendarApi(now: () => _saturdayMorning.add(const Duration(minutes: 150)));

    expect((await early.askKevin(whenAmIFree, _zone)).sources, isEmpty);
    final answer = await late.askKevin(whenAmIFree, _zone);
    expect(answer.answer, 'You are free today from 11:45 am, after Call Grandma.');
    expect(answer.sources.single.title, 'Call Grandma');
  });
}
