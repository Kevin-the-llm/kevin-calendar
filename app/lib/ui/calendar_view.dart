// The views, and which days each one shows.
import '../data/days.dart';
import '../data/models.dart';

enum CalendarView {
  day('Day'),
  week('Week');

  const CalendarView(this.label);

  final String label;

  /// The view that the person's settings ask for at the start.
  static CalendarView atStart(Settings settings, {required bool isWide}) {
    for (final view in values) {
      if (view.name == settings.defaultView) return view;
    }
    return isWide ? week : day;
  }

  /// The days that the view shows when it is on [day].
  List<DateTime> daysAround(DateTime day, Settings settings) {
    if (this == CalendarView.day) return [day];
    final firstDay = weekOf(day, settings.weekStart);
    final days = <DateTime>[];
    for (var column = 0; column < DateTime.daysPerWeek; column++) {
      final weekday = addDays(firstDay, column);
      final isWeekend = weekday.weekday >= DateTime.saturday;
      if (settings.showWeekends || !isWeekend) days.add(weekday);
    }
    return days;
  }

  /// The day to be on after going [steps] periods forward, or back.
  DateTime step(DateTime day, int steps) {
    final daysPerStep = this == CalendarView.day ? 1 : DateTime.daysPerWeek;
    return addDays(day, steps * daysPerStep);
  }
}
