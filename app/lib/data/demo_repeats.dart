// When a repeating event happens, for the demo, which has no server. It knows
// only the rules that the editor makes.
import 'days.dart';
import 'repeat_rule.dart';

/// The starts of a repeating event until the end of [lastDay]. Its own [start]
/// always counts, even when the rule skips it.
List<DateTime> listDemoOccurrences(RepeatRule rule, DateTime start, DateTime lastDay) {
  final timeOfDay = start.difference(dayOf(start));
  final until = rule.until;
  final end = until != null && until.isBefore(lastDay) ? until : lastDay;
  final starts = <DateTime>[];
  var isFull = false;
  for (var period = 0; !isFull; period++) {
    if (_firstDayOfPeriod(rule, dayOf(start), period).isAfter(end)) break;
    for (final day in _daysOfPeriod(rule, dayOf(start), period)) {
      isFull = rule.count != null && starts.length >= rule.count!;
      if (isFull || day.isAfter(end)) break;
      if (!day.isBefore(dayOf(start))) starts.add(day.add(timeOfDay));
    }
  }
  if (!starts.contains(start) && !dayOf(start).isAfter(end)) starts.insert(0, start);
  return starts;
}

/// The first day of the day, week, month or year that a rule gets to after
/// [period] steps.
DateTime _firstDayOfPeriod(RepeatRule rule, DateTime firstDay, int period) {
  final steps = period * rule.interval;
  return switch (rule.unit) {
    RepeatUnit.day => addDays(firstDay, steps),
    RepeatUnit.week => addDays(
      weekOf(firstDay, _weekStartNames[rule.weekStart] ?? 'monday'),
      steps * DateTime.daysPerWeek,
    ),
    RepeatUnit.month => addMonths(firstDay, steps),
    RepeatUnit.year => DateTime.utc(firstDay.year + steps),
  };
}

const _weekStartNames = {'SA': 'saturday', 'SU': 'sunday'};

/// The days that the rule takes in that period, the earliest first.
List<DateTime> _daysOfPeriod(RepeatRule rule, DateTime firstDay, int period) {
  final periodStart = _firstDayOfPeriod(rule, firstDay, period);
  switch (rule.unit) {
    case RepeatUnit.day:
      return [periodStart];
    case RepeatUnit.week:
      final weekdays = rule.weekdays.isEmpty ? {firstDay.weekday} : rule.weekdays;
      final days = <DateTime>[];
      for (var index = 0; index < DateTime.daysPerWeek; index++) {
        final day = addDays(periodStart, index);
        if (weekdays.contains(day.weekday)) days.add(day);
      }
      return days;
    case RepeatUnit.month:
      return _dayOfMonth(rule, firstDay, periodStart);
    case RepeatUnit.year:
      final day = DateTime.utc(periodStart.year, firstDay.month, firstDay.day);
      // 29 February is only in leap years.
      return day.day == firstDay.day ? [day] : [];
  }
}

/// The one day that a monthly rule takes, or none in a month without it.
List<DateTime> _dayOfMonth(RepeatRule rule, DateTime firstDay, DateTime month) {
  final lastDay = addDays(addMonths(month, 1), -1);
  final weekOfMonth = rule.weekOfMonth;
  if (weekOfMonth == null) {
    final monthDay = rule.monthDay ?? firstDay.day;
    if (monthDay == last) return [lastDay];
    return monthDay > lastDay.day ? [] : [addDays(month, monthDay - 1)];
  }
  final weekday = rule.weekdays.single;
  if (weekOfMonth == last) {
    return [addDays(lastDay, -((lastDay.weekday - weekday) % DateTime.daysPerWeek))];
  }
  final firstOfWeekday = addDays(month, (weekday - month.weekday) % DateTime.daysPerWeek);
  final day = addDays(firstOfWeekday, (weekOfMonth - 1) * DateTime.daysPerWeek);
  return day.month == month.month ? [day] : [];
}
