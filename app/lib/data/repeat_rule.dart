// The repeat rules that the editor can make. The service works out when a
// repeating event happens, so this only reads, writes and describes a rule.
import 'days.dart';

enum RepeatUnit {
  day('DAILY'),
  week('WEEKLY'),
  month('MONTHLY'),
  year('YEARLY');

  const RepeatUnit(this.frequency);

  /// Its name in a rule.
  final String frequency;
}

const _weekdayCodes = ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU'];

const workdays = {1, 2, 3, 4, 5};

/// Counts from the end, for the last day or the last Friday of a month.
const last = -1;

/// A rule in parts. Rules of imported events can have others: then [read]
/// returns null and the app leaves the rule as it is.
class RepeatRule {
  const RepeatRule({
    required this.unit,
    this.interval = 1,
    this.weekdays = const {},
    this.monthDay,
    this.weekOfMonth,
    this.until,
    this.count,
    this.weekStart,
  });

  final RepeatUnit unit;

  /// Every this many units.
  final int interval;

  /// 1 for Monday to 7 for Sunday. A weekly rule can have several. A monthly
  /// one has one, together with [weekOfMonth].
  final Set<int> weekdays;

  /// The day of a monthly rule, or [last].
  final int? monthDay;

  /// 3 for the third Tuesday, or [last] for the last one.
  final int? weekOfMonth;

  /// The last day it can happen on.
  final DateTime? until;

  /// How many times it happens.
  final int? count;

  /// MO, SA or SU. It decides which weeks a rule for every other week takes.
  final String? weekStart;

  /// Reads a rule like FREQ=WEEKLY;BYDAY=MO. Returns null when the editor can't
  /// show it.
  static RepeatRule? read(String rule) {
    final parts = <String, String>{};
    for (final part in rule.split(';')) {
      final [name, ...values] = part.split('=');
      if (values.length != 1) return null;
      parts[name] = values.single;
    }
    const knownParts = {'FREQ', 'INTERVAL', 'BYDAY', 'BYMONTHDAY', 'UNTIL', 'COUNT', 'WKST'};
    if (!knownParts.containsAll(parts.keys)) return null;
    final unit = _readUnit(parts['FREQ']);
    if (unit == null) return null;
    final monthDay = parts['BYMONTHDAY'];
    if (monthDay != null && (unit != RepeatUnit.month || int.tryParse(monthDay) == null)) {
      return null;
    }
    final days = _readWeekdays(parts['BYDAY'], unit);
    if (days == null) return null;
    final (weekdays, weekOfMonth) = days;
    return RepeatRule(
      unit: unit,
      interval: int.tryParse(parts['INTERVAL'] ?? '') ?? 1,
      weekdays: weekdays,
      monthDay: monthDay == null ? null : int.parse(monthDay),
      weekOfMonth: weekOfMonth,
      until: _readUntil(parts['UNTIL']),
      count: int.tryParse(parts['COUNT'] ?? ''),
      weekStart: parts['WKST'],
    );
  }

  static RepeatUnit? _readUnit(String? frequency) {
    for (final unit in RepeatUnit.values) {
      if (unit.frequency == frequency) return unit;
    }
    return null;
  }

  /// The weekdays of MO,WE, or the weekday and the week of 3TU. Null for
  /// anything else.
  static (Set<int>, int?)? _readWeekdays(String? text, RepeatUnit unit) {
    if (text == null) return (const {}, null);
    if (unit == RepeatUnit.month) {
      final match = RegExp(r'^(-1|[1-5])([A-Z]{2})$').firstMatch(text);
      final weekday = _weekdayCodes.indexOf(match?.group(2) ?? '') + 1;
      return weekday == 0 ? null : ({weekday}, int.parse(match!.group(1)!));
    }
    if (unit != RepeatUnit.week) return null;
    final weekdays = <int>{};
    for (final code in text.split(',')) {
      final weekday = _weekdayCodes.indexOf(code) + 1;
      if (weekday == 0) return null;
      weekdays.add(weekday);
    }
    return (weekdays, null);
  }

  /// Reads a day like 20270131. Imported rules can have a time behind it.
  static DateTime? _readUntil(String? text) {
    if (text == null || text.length < 8) return null;
    return DateTime.tryParse('${text.substring(0, 8)}T000000Z');
  }

  String write() {
    final until = this.until;
    final sortedWeekdays = weekdays.toList()..sort();
    final codes = [for (final weekday in sortedWeekdays) _weekdayCodes[weekday - 1]];
    return [
      'FREQ=${unit.frequency}',
      if (interval > 1) 'INTERVAL=$interval',
      if (interval > 1 && unit == RepeatUnit.week && weekStart != null) 'WKST=$weekStart',
      if (codes.isNotEmpty) 'BYDAY=${weekOfMonth ?? ''}${codes.join(',')}',
      if (monthDay != null) 'BYMONTHDAY=$monthDay',
      if (until != null) 'UNTIL=${writeDay(until).replaceAll('-', '')}',
      if (count != null) 'COUNT=$count',
    ].join(';');
  }

  /// Whether it is on the same days of the week, month or year as [other]. How
  /// often and until when can differ.
  bool hasSameDaysAs(RepeatRule other) =>
      unit == other.unit &&
      weekdays.length == other.weekdays.length &&
      weekdays.containsAll(other.weekdays) &&
      monthDay == other.monthDay &&
      weekOfMonth == other.weekOfMonth;

  /// The rule for the event when its first day moves, so that "every Monday"
  /// becomes "every Tuesday" for an event that moves to a Tuesday.
  RepeatRule movedWith(DateTime oldDay, DateTime newDay) {
    var newWeekdays = weekdays;
    if (weekdays.contains(oldDay.weekday)) {
      newWeekdays = {...weekdays.where((it) => it != oldDay.weekday), newDay.weekday};
    }
    return RepeatRule(
      unit: unit,
      interval: interval,
      weekdays: newWeekdays,
      monthDay: monthDay == null ? null : _moveMonthDay(newDay),
      weekOfMonth: weekOfMonth == null ? null : _moveWeekOfMonth(newDay),
      until: until,
      count: count,
      weekStart: weekStart,
    );
  }

  int _moveMonthDay(DateTime newDay) => monthDay == last && isLastDay(newDay) ? last : newDay.day;

  int _moveWeekOfMonth(DateTime newDay) =>
      weekOfMonth == last && isInLastWeek(newDay) ? last : weekOfMonthOf(newDay);
}

/// 3 when [day] is the third Tuesday of its month.
int weekOfMonthOf(DateTime day) => (day.day - 1) ~/ DateTime.daysPerWeek + 1;

bool isLastDay(DateTime day) => addDays(day, 1).day == 1;

/// True when [day] is the last one of its weekday in the month.
bool isInLastWeek(DateTime day) => addDays(day, DateTime.daysPerWeek).month != day.month;
