import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/calendar_entry.dart';
import 'package:kevincalendar/data/models.dart';
import 'package:kevincalendar/data/reminders.dart';
import 'package:kevincalendar/data/zone_clock.dart';
import 'package:kevincalendar/ui/dates.dart';
import 'package:kevincalendar/ui/reminder_words.dart';

const _calendar = Calendar(
  id: 'c_personal',
  name: 'Personal',
  colour: 'indigo',
  reminders: [30],
  allDayReminders: [420],
);

/// Paris, where the clocks go forward on 29 March 2026.
final _paris = ZoneClock([
  ZoneOffset(from: DateTime.utc(2026), minutes: 60),
  ZoneOffset(from: DateTime.utc(2026, 3, 29, 1), minutes: 120),
]);

const _timeWords = TimeWords(uses24Hours: false);

CalendarEntry _makeEntry(DateTime start, {bool allDay = false, List<int>? reminders}) {
  final end = start.add(allDay ? const Duration(days: 1) : const Duration(hours: 1));
  final instance = Instance(
    eventId: 'lunch',
    calendarId: _calendar.id,
    title: 'Lunch',
    location: 'Park',
    allDay: allDay,
    start: start,
    end: end,
    reminders: reminders,
  );
  return CalendarEntry(
    instance: instance,
    calendar: _calendar,
    start: allDay ? start : _paris.clockTimeAt(start),
    end: allDay ? end : _paris.clockTimeAt(end),
  );
}

List<DateTime> _listTimes(CalendarEntry entry) => [
  for (final reminder in remindersOf(entry, _paris)) reminder.at,
];

void main() {
  test('an event reminds as its calendar says, or as it says itself', () {
    final start = DateTime.utc(2026, 1, 5, 12);

    expect(_listTimes(_makeEntry(start)), [DateTime.utc(2026, 1, 5, 11, 30)]);
    expect(_listTimes(_makeEntry(start, reminders: const [])), isEmpty);
    expect(_listTimes(_makeEntry(start, reminders: const [0, 1440])), [
      start,
      DateTime.utc(2026, 1, 4, 12),
    ]);
  });

  test('an all-day reminder is at a time on the clock, also when the clocks change', () {
    final winterDay = DateTime.utc(2026, 1, 5);
    final firstSummerDay = DateTime.utc(2026, 3, 30);

    // Five in the afternoon on the day before.
    expect(_listTimes(_makeEntry(winterDay, allDay: true)), [DateTime.utc(2026, 1, 4, 16)]);
    expect(_listTimes(_makeEntry(firstSummerDay, allDay: true)), [DateTime.utc(2026, 3, 29, 15)]);
    // Nine in the morning on the day itself.
    expect(_listTimes(_makeEntry(winterDay, allDay: true, reminders: const [-540])), [
      DateTime.utc(2026, 1, 5, 8),
    ]);
  });

  test('an all-day event is over at midnight on the own clock', () {
    final day = _makeEntry(DateTime.utc(2026, 1, 5), allDay: true);
    expect(remindersOf(day, _paris).single.overAt, DateTime.utc(2026, 1, 5, 23));

    final lunch = _makeEntry(DateTime.utc(2026, 1, 5, 12));
    expect(remindersOf(lunch, _paris).single.overAt, DateTime.utc(2026, 1, 5, 13));
  });

  test('a reminder in words', () {
    String words(int minutes, {bool allDay = false}) =>
        reminderWords(minutes, _timeWords, allDay: allDay);

    expect(words(0), 'When it starts');
    expect(words(1), '1 minute before');
    expect(words(90), '90 minutes before');
    expect(words(120), '2 hours before');
    expect(words(1440), '1 day before');
    expect(words(2 * 7 * 1440), '2 weeks before');
    expect(words(-540, allDay: true), 'On the day at 9:00 am');
    expect(words(420, allDay: true), 'The day before at 5:00 pm');
    expect(words(2 * 1440 - 540, allDay: true), '2 days before at 9:00 am');
    expect(words(0, allDay: true), 'On the day at 12:00 am');
  });

  test('what a reminder says depends on the day it rings', () {
    final entry = _makeEntry(DateTime.utc(2026, 1, 5, 12));
    String text(int day) => reminderText(entry, DateTime.utc(2026, 1, day), _timeWords);

    expect(text(5), 'Today, 1:00 to 2:00 pm, Park');
    expect(text(4), 'Tomorrow, 1:00 to 2:00 pm, Park');
    expect(text(2), 'Monday 5 January 2026, 1:00 to 2:00 pm, Park');
  });
}
