// Days and clock times.
//
// A DateTime in UTC stands for what a clock on the wall shows, so 14:00 is
// 14:00 whatever zone the device is in. A day is its 00:00. Adding a day never
// runs into a clock change that way.

const oneDay = Duration(days: 1);

DateTime dayOf(DateTime clockTime) => DateTime.utc(clockTime.year, clockTime.month, clockTime.day);

/// The day [count] days after [day], or before it when negative.
DateTime addDays(DateTime day, int count) => DateTime.utc(day.year, day.month, day.day + count);

/// The [end] of something, moved to [timeOfDay]. What is shorter than a day stays
/// so: an earlier time than the start's means the next day, like 10 pm to 1 am.
DateTime endAtTime(
  DateTime start,
  DateTime end,
  Duration timeOfDay, {
  bool canBeBeforeStart = false,
}) {
  final isShort = dayOf(start) == dayOf(end) || end.difference(start) < oneDay;
  final day = isShort ? dayOf(start) : dayOf(end);
  final newEnd = day.add(timeOfDay);
  if (newEnd.isBefore(start) && !canBeBeforeStart) return addDays(day, 1).add(timeOfDay);
  return newEnd;
}

/// The first day of the month [count] months after [day]'s month.
DateTime addMonths(DateTime day, int count) => DateTime.utc(day.year, day.month + count);

DateTime monthOf(DateTime day) => DateTime.utc(day.year, day.month);

/// The first day of [day]'s week. [weekStart] is a setting: monday, saturday
/// or sunday.
DateTime weekOf(DateTime day, String weekStart) {
  final firstWeekday = switch (weekStart) {
    'saturday' => DateTime.saturday,
    'sunday' => DateTime.sunday,
    _ => DateTime.monday,
  };
  final daysIntoWeek = (day.weekday - firstWeekday) % DateTime.daysPerWeek;
  return addDays(day, -daysIntoWeek);
}

/// The same day of the month [count] months later, or that month's last day.
DateTime sameDayInMonth(DateTime day, int count) {
  final lastDay = addDays(addMonths(day, count + 1), -1);
  return day.day > lastDay.day ? lastDay : addDays(addMonths(day, count), day.day - 1);
}

/// The ISO number of the week that starts on [firstDay]. A week belongs to the
/// year that its Thursday is in.
int weekNumber(DateTime firstDay) {
  final daysToThursday = (DateTime.thursday - firstDay.weekday) % DateTime.daysPerWeek;
  final thursday = addDays(firstDay, daysToThursday);
  return daysBetween(DateTime.utc(thursday.year), thursday) ~/ DateTime.daysPerWeek + 1;
}

int daysBetween(DateTime firstDay, DateTime dayAfter) => dayAfter.difference(firstDay).inDays;

/// A day as the API writes it, like 2026-12-25.
String writeDay(DateTime day) => day.toIso8601String().substring(0, 10);

/// A moment as the API writes it, like 2026-12-25T13:00:00Z.
String writeMoment(DateTime moment) => '${moment.toUtc().toIso8601String().substring(0, 19)}Z';

/// A clock time as the API writes it, like 2026-12-25T14:00.
String writeClockTime(DateTime clockTime) => clockTime.toIso8601String().substring(0, 16);

/// Like "18:00".
String writeTimeOfDay(DateTime clockTime) => clockTime.toIso8601String().substring(11, 16);

/// Reads a day or a clock time of the API.
DateTime readDayOrClockTime(String text) {
  final isDay = !text.contains('T');
  return DateTime.parse(isDay ? '${text}T00:00Z' : '${text}Z');
}
