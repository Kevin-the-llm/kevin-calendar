// When to remind the person of what. A phone sets its alarms from this, and an
// open page its timers.
import 'calendar_entry.dart';
import 'zone_clock.dart';

/// A calendar can remind up to four weeks before an event.
const longestReminder = Duration(days: 28);

/// One reminder for one time that an event happens.
class Reminder {
  const Reminder({required this.entry, required this.at});

  final CalendarEntry entry;

  /// The UTC moment to remind the person.
  final DateTime at;

  /// The same for the same reminder, each time it is worked out.
  String get key {
    final instance = entry.instance;
    final start = instance.start.millisecondsSinceEpoch;
    return '${instance.eventId} $start ${at.millisecondsSinceEpoch}';
  }
}

/// The person's reminders for [entry], in minutes before its start.
List<int> reminderMinutesOf(CalendarEntry entry) {
  final own = entry.instance.reminders;
  if (own != null) return own;
  return entry.instance.allDay ? entry.calendar.allDayReminders : entry.calendar.reminders;
}

/// The reminders for [entry]. An all-day event starts at midnight on the
/// person's own clock.
List<Reminder> remindersOf(CalendarEntry entry, ZoneClock zoneClock) {
  final reminders = <Reminder>[];
  for (final minutes in reminderMinutesOf(entry)) {
    final before = Duration(minutes: minutes);
    final at = entry.instance.allDay
        ? zoneClock.momentAt(entry.start.subtract(before))
        : entry.instance.start.subtract(before);
    reminders.add(Reminder(entry: entry, at: at));
  }
  return reminders;
}
