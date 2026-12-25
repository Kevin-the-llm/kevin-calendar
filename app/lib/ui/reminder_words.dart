import '../data/calendar_entry.dart';
import '../data/days.dart';
import 'dates.dart';

/// Times that are offered without typing, in minutes before the start.
const commonReminders = [0, 10, 30, 60, 24 * 60];

/// The same for an all-day event, which starts at midnight.
const commonAllDayReminders = [-9 * 60, 7 * 60, (24 + 7) * 60];

/// Like "30 minutes before" or "The day before at 5:00 pm".
String reminderWords(int minutes, TimeWords timeWords, {required bool allDay}) {
  if (allDay) return _allDayWords(minutes, timeWords);
  if (minutes == 0) return 'When it starts';
  return '${_lengthWords(minutes)} before';
}

String _allDayWords(int minutes, TimeWords timeWords) {
  // Any day does: only the time and the number of days count.
  final midnight = DateTime.utc(2026, 1, 31);
  final moment = midnight.subtract(Duration(minutes: minutes));
  final daysBefore = daysBetween(dayOf(moment), midnight);
  final day = switch (daysBefore) {
    0 => 'On the day',
    1 => 'The day before',
    _ => '$daysBefore days before',
  };
  return '$day at ${timeWords.time(moment)}';
}

String _lengthWords(int minutes) {
  const minutesInADay = 24 * 60;
  if (minutes % (7 * minutesInADay) == 0) return _count(minutes ~/ (7 * minutesInADay), 'week');
  if (minutes % minutesInADay == 0) return _count(minutes ~/ minutesInADay, 'day');
  if (minutes % 60 == 0) return _count(minutes ~/ 60, 'hour');
  return _count(minutes, 'minute');
}

String _count(int count, String unit) => '$count $unit${count == 1 ? '' : 's'}';

/// Several reminders in one line, or "No reminders".
String remindersInWords(List<int> reminders, TimeWords timeWords, {required bool allDay}) {
  if (reminders.isEmpty) return 'No reminders';
  final words = [
    for (final minutes in reminders) reminderWords(minutes, timeWords, allDay: allDay),
  ];
  return words.join('\n');
}

/// What a reminder says under the title: when the event is, as seen on
/// [ringDay], and where.
String reminderText(CalendarEntry entry, DateTime ringDay, TimeWords timeWords) {
  final startDay = dayOf(entry.start);
  final day = switch (daysBetween(ringDay, startDay)) {
    0 => 'Today',
    1 => 'Tomorrow',
    _ => fullDay(startDay),
  };
  final location = entry.instance.location.isEmpty ? '' : ', ${entry.instance.location}';
  if (entry.instance.allDay) return '$day$location';
  final endsOnSameDay = dayOf(entry.end) == startDay && entry.end != entry.start;
  final time = endsOnSameDay
      ? timeWords.range(entry.start, entry.end)
      : timeWords.time(entry.start);
  return '$day, $time$location';
}
