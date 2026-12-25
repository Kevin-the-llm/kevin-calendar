// The views, and which days each one shows.
import '../data/days.dart';
import '../data/models.dart';

/// The length of the custom view on a phone, which has no room for more.
const customDaysOnPhone = 3;

/// How many days have room beside each other in [width], with the hours. Large
/// text needs wider days.
int mostDaysIn(double width, double textScale) {
  const hoursWidth = 56, narrowestDay = 48;
  if (textScale <= 1.3) return DateTime.daysPerWeek;
  final count = (width - hoursWidth) ~/ (narrowestDay * textScale);
  return count.clamp(1, DateTime.daysPerWeek);
}

enum CalendarView {
  schedule,
  day,
  week,
  month,
  year,
  custom;

  /// The views to choose from. A phone has the year in its pull-down month.
  static List<CalendarView> choices({required bool isWide}) =>
      isWide ? [day, week, month, year, schedule, custom] : [schedule, day, custom, week, month];

  /// The view that the person's settings ask for at the start.
  static CalendarView atStart(Settings settings, {required bool isWide}) {
    for (final view in values) {
      if (view.name == settings.defaultView) return view;
    }
    return isWide ? week : schedule;
  }

  /// Drawn as rows of weeks, like the month.
  bool showsWeekRows(int customDays) =>
      this == month || (this == custom && customDays > DateTime.daysPerWeek);

  /// The name to show. [customDays] is the length of the custom view.
  String label(int customDays) => switch (this) {
    schedule => 'Schedule',
    day => 'Day',
    week => 'Week',
    month => 'Month',
    year => 'Year',
    custom => customViewWords(customDays),
  };

  /// How far the arrows go, for "Next week" and the like.
  String period(int customDays) => switch (this) {
    schedule => 'month',
    day || week || month || year => name,
    custom => customViewWords(customDays),
  };

  /// The days that the view shows when it is on [day]. The schedule has these
  /// at first, and more as the person scrolls.
  List<DateTime> daysAround(DateTime day, Settings settings, int customDays) {
    switch (this) {
      case CalendarView.schedule:
        return _daysBetween(day, addMonths(day, 2));
      case CalendarView.day:
        return [day];
      case CalendarView.week:
        final firstDay = weekOf(day, settings.weekStart);
        return _withoutHiddenDays(
          _daysBetween(firstDay, addDays(firstDay, DateTime.daysPerWeek)),
          settings,
        );
      case CalendarView.month:
        return _withoutHiddenDays(daysOfMonthRows(day, settings.weekStart), settings);
      case CalendarView.year:
        return _daysBetween(DateTime.utc(day.year), DateTime.utc(day.year + 1));
      case CalendarView.custom:
        if (!showsWeekRows(customDays)) return _daysBetween(day, addDays(day, customDays));
        final firstDay = weekOf(day, settings.weekStart);
        return _withoutHiddenDays(_daysBetween(firstDay, addDays(firstDay, customDays)), settings);
    }
  }

  /// The day to be on after going [steps] periods forward, or back.
  DateTime step(DateTime day, int steps, int customDays) => switch (this) {
    CalendarView.day => addDays(day, steps),
    week => addDays(day, steps * DateTime.daysPerWeek),
    custom => addDays(day, steps * customDays),
    month || schedule => sameDayInMonth(day, steps),
    year => sameDayInMonth(day, steps * DateTime.monthsPerYear),
  };
}

/// Like "4 days" or "2 weeks".
String customViewWords(int days) {
  if (days <= DateTime.daysPerWeek) return '$days days';
  return '${days ~/ DateTime.daysPerWeek} weeks';
}

/// The days of [day]'s month, with the rest of its first and last week.
List<DateTime> daysOfMonthRows(DateTime day, String weekStart) {
  final firstDay = weekOf(monthOf(day), weekStart);
  final lastWeek = weekOf(addDays(addMonths(day, 1), -1), weekStart);
  return _daysBetween(firstDay, addDays(lastWeek, DateTime.daysPerWeek));
}

List<DateTime> _daysBetween(DateTime firstDay, DateTime dayAfter) {
  final days = <DateTime>[];
  for (var day = firstDay; day.isBefore(dayAfter); day = addDays(day, 1)) {
    days.add(day);
  }
  return days;
}

List<DateTime> _withoutHiddenDays(List<DateTime> days, Settings settings) {
  if (settings.showWeekends) return days;
  return days.where((day) => day.weekday < DateTime.saturday).toList();
}
