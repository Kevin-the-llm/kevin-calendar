// Days and times in words. Clock times are as in data/days.dart.
import '../data/calendar_data.dart';
import '../data/days.dart';

const _monthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

const _weekdayNames = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

/// Like "December".
String monthName(DateTime day) => _monthNames[day.month - 1];

/// Like "Dec".
String shortMonthName(DateTime day) => monthName(day).substring(0, 3);

/// Like "December 2026".
String monthAndYear(DateTime day) => '${monthName(day)} ${day.year}';

/// Like "Friday".
String weekdayName(DateTime day) => weekdayOf(day.weekday);

/// The name of a weekday from 1 for Monday to 7 for Sunday.
String weekdayOf(int weekday) => _weekdayNames[weekday - 1];

/// Like "FRI".
String shortWeekdayName(DateTime day) => weekdayName(day).substring(0, 3).toUpperCase();

/// Like "Sunday 27 December 2026".
String fullDay(DateTime day) => '${weekdayName(day)} ${day.day} ${monthAndYear(day)}';

/// The months of a range, like "December 2026" or "Dec 2026 to Jan 2027".
String monthsOf(DateTime firstDay, DateTime dayAfter) {
  final lastDay = addDays(dayAfter, -1);
  if (monthOf(firstDay) == monthOf(lastDay)) return monthAndYear(firstDay);
  final firstYear = firstDay.year == lastDay.year ? '' : ' ${firstDay.year}';
  return '${shortMonthName(firstDay)}$firstYear to ${shortMonthName(lastDay)} ${lastDay.year}';
}

/// Writes times the way the person's settings say.
class TimeWords {
  const TimeWords({required this.uses24Hours});

  /// [timeFormat] is the setting: 12h or 24h.
  factory TimeWords.of(String timeFormat) => TimeWords(uses24Hours: timeFormat == '24h');

  final bool uses24Hours;

  /// Like "2:00 pm" or "14:00".
  String time(DateTime clockTime) {
    if (uses24Hours) return _digits(clockTime);
    return '${_digits(clockTime)} ${_half(clockTime)}';
  }

  /// Like "2:00" or "14:00", where there is no room for more.
  String shortTime(DateTime clockTime) => _digits(clockTime);

  /// Like "2:00 to 3:30 pm", "11:00 am to 12:00 pm" or "14:00 to 15:30".
  String range(DateTime start, DateTime end) {
    final sharesHalf = !uses24Hours && dayOf(start) == dayOf(end) && _half(start) == _half(end);
    return '${sharesHalf ? _digits(start) : time(start)} to ${time(end)}';
  }

  /// The label beside a line of the grid, like "2 pm" or "14:00".
  String hour(int hour) {
    final clockTime = DateTime.utc(2000, 1, 1, hour);
    return uses24Hours ? _digits(clockTime) : '${_hourOf12(hour)} ${_half(clockTime)}';
  }

  /// When an entry happens, for a list under its day.
  String entryTime(CalendarEntry entry) {
    if (entry.isTask && !entry.instance.allDay) return time(entry.start);
    if (entry.instance.allDay) return 'All day';
    if (entry.isLong) return '${shortDayAndTime(entry.start)} to ${shortDayAndTime(entry.end)}';
    if (entry.start == entry.end) return time(entry.start);
    return range(entry.start, entry.end);
  }

  /// The time with the place, or with the calendar for a whole day.
  String entryTimeAndPlace(CalendarEntry entry) {
    final time = entryTime(entry);
    if (entry.instance.location.isNotEmpty) return '$time, ${entry.instance.location}';
    return entry.instance.allDay ? '$time, ${entry.calendar.name}' : time;
  }

  /// When an entry happens, with its day.
  String entryDayAndTime(CalendarEntry entry) {
    final isAllDay = entry.instance.allDay;
    // A task has no length. The grid only gives it one to be seen.
    final end = entry.isTask && !isAllDay ? entry.start : entry.end;
    return dayAndTime(entry.start, end, allDay: isAllDay);
  }

  /// Like "Friday 25 December 2026, 2:00 to 3:30 pm". When [allDay], [end] is the
  /// day after the last one.
  String dayAndTime(DateTime start, DateTime end, {required bool allDay}) {
    if (allDay) {
      final lastDay = addDays(end, -1);
      if (lastDay == start) return fullDay(start);
      return '${fullDay(start)} to ${fullDay(lastDay)}';
    }
    if (start == end) return '${fullDay(start)}, ${time(start)}';
    if (dayOf(start) == dayOf(end)) return '${fullDay(start)}, ${range(start, end)}';
    return '${fullDay(start)}, ${time(start)} to ${fullDay(end)}, ${time(end)}';
  }

  /// Like "28 Dec 2:00 pm".
  String shortDayAndTime(DateTime clockTime) =>
      '${clockTime.day} ${shortMonthName(clockTime)} ${time(clockTime)}';

  String _digits(DateTime clockTime) {
    final minutes = clockTime.minute.toString().padLeft(2, '0');
    if (uses24Hours) return '${clockTime.hour.toString().padLeft(2, '0')}:$minutes';
    return '${_hourOf12(clockTime.hour)}:$minutes';
  }

  String _half(DateTime clockTime) => clockTime.hour < 12 ? 'am' : 'pm';

  int _hourOf12(int hour) => hour % 12 == 0 ? 12 : hour % 12;
}

/// The city of a zone name, like "New York" for America/New_York.
String zoneWords(String timeZone) => timeZone.split('/').last.replaceAll('_', ' ');

/// Like "UTC+1" or "UTC-3:30".
String offsetWords(int offsetMinutes) {
  final sign = offsetMinutes < 0 ? '-' : '+';
  final hours = offsetMinutes.abs() ~/ Duration.minutesPerHour;
  final minutes = offsetMinutes.abs() % Duration.minutesPerHour;
  if (minutes == 0) return 'UTC$sign$hours';
  return 'UTC$sign$hours:${minutes.toString().padLeft(2, '0')}';
}
