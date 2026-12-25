// Days and clock times.
//
// A DateTime in UTC stands for what a clock on the wall shows, so 14:00 is
// 14:00 whatever zone the device is in. A day is its 00:00. Adding a day never
// runs into a clock change that way.

const oneDay = Duration(days: 1);

DateTime dayOf(DateTime clockTime) => DateTime.utc(clockTime.year, clockTime.month, clockTime.day);

/// The day [count] days after [day], or before it when negative.
DateTime addDays(DateTime day, int count) => DateTime.utc(day.year, day.month, day.day + count);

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

int daysBetween(DateTime firstDay, DateTime dayAfter) => dayAfter.difference(firstDay).inDays;

/// A day as the API writes it, like 2026-12-25.
String writeDay(DateTime day) => day.toIso8601String().substring(0, 10);

/// A clock time as the API writes it, like 2026-12-25T14:00.
String writeClockTime(DateTime clockTime) => clockTime.toIso8601String().substring(0, 16);

/// Reads a day or a clock time of the API.
DateTime readDayOrClockTime(String text) {
  final isDay = !text.contains('T');
  return DateTime.parse(isDay ? '${text}T00:00Z' : '${text}Z');
}
