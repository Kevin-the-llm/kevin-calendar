// When to remind the person of what. A phone sets its alarms from this, and an
// open page its timers.
import 'calendar_entry.dart';
import 'models.dart';
import 'zone_clock.dart';

/// A calendar can remind up to four weeks before an event.
const longestReminder = Duration(days: 28);

/// One reminder for one time that an event happens.
class Reminder {
  const Reminder({required this.entry, required this.at, required this.overAt});

  final CalendarEntry entry;

  /// The UTC moment to remind the person.
  final DateTime at;

  /// The UTC moment from which it is too late to remind the person.
  final DateTime overAt;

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

/// When home sends the person an email about [event], in minutes before its start.
List<int> emailReminderMinutesOf(Event event, Calendar calendar) {
  final own = event.emailReminders;
  if (own != null) return own;
  return event.allDay ? calendar.allDayEmailReminders : calendar.emailReminders;
}

/// The reminders for [entry]. An all-day event starts at midnight on the
/// person's own clock.
List<Reminder> remindersOf(CalendarEntry entry, ZoneClock zoneClock) {
  final reminders = <Reminder>[];
  final overAt = _overAt(entry, zoneClock);
  for (final minutes in reminderMinutesOf(entry)) {
    final before = Duration(minutes: minutes);
    final at = entry.instance.allDay
        ? zoneClock.momentAt(entry.start.subtract(before))
        : entry.instance.start.subtract(before);
    reminders.add(Reminder(entry: entry, at: at, overAt: overAt));
  }
  return reminders;
}

/// The moment [entry] is over. An event without a length still counts for a
/// while after its start.
DateTime _overAt(CalendarEntry entry, ZoneClock zoneClock) {
  final instance = entry.instance;
  if (instance.allDay) return zoneClock.momentAt(entry.end);
  final hourAfterStart = instance.start.add(const Duration(hours: 1));
  return instance.end.isAfter(hourAfterStart) ? instance.end : hourAfterStart;
}
