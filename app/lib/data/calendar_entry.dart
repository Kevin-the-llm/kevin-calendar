import 'days.dart';
import 'models.dart';

/// One time that an event happens, in the person's own zone.
class CalendarEntry {
  const CalendarEntry({
    required this.instance,
    required this.calendar,
    required this.start,
    required this.end,
    this.task,
    this.canMoveTask = false,
  });

  final Instance instance;
  final Calendar calendar;

  /// Clock times, as in days.dart. For an all-day event they are days, and
  /// [end] is the day after the last one.
  final DateTime start, end;

  /// The task from Kevin Tasks that this shows. Null for an event.
  final DayTask? task;

  /// Whether home lets this app move and finish [task].
  final bool canMoveTask;

  bool get isTask => task != null;

  String get title => instance.title.isEmpty ? '(No title)' : instance.title;

  bool get canChange => calendar.canChangeEvents && !instance.detailsHidden;

  /// Whether it can go to another day or time. A task has no length to change.
  bool get canMove => (canChange && !instance.isBirthday) || canMoveTask;

  String get colour => instance.colour ?? calendar.colour;

  /// Drawn in the row above the hours: a whole day or longer.
  bool get isLong => instance.allDay || end.difference(start) >= oneDay;

  bool startsOn(DateTime day) => dayOf(start) == day;

  /// True when any part of it falls on [day].
  bool isOn(DateTime day) => isBetween(day, addDays(day, 1));

  /// True when any part of it falls between [firstDay] and before [dayAfter].
  bool isBetween(DateTime firstDay, DateTime dayAfter) {
    if (!start.isBefore(dayAfter)) return false;
    return end.isAfter(firstDay) || !start.isBefore(firstDay);
  }
}

/// The earliest first, and the longest of those.
int compareEntries(CalendarEntry first, CalendarEntry second) {
  final byStart = first.start.compareTo(second.start);
  if (byStart != 0) return byStart;
  if (first.isLong != second.isLong) return first.isLong ? -1 : 1;
  final byEnd = second.end.compareTo(first.end);
  if (byEnd != 0) return byEnd;
  return first.instance.eventId.compareTo(second.instance.eventId);
}
