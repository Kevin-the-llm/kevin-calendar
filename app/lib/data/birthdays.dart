// Birthdays: whole days that come back every year. They start on the day of birth
// when its year is known.
import 'days.dart';
import 'event_draft.dart';
import 'models.dart';

/// For someone born on 29 February. In other years it is on the 28th.
const _leapDayRule = 'FREQ=MONTHLY;INTERVAL=12;BYMONTHDAY=-1';

/// A draft for a new birthday on [day]. Its year doesn't count.
EventDraft newBirthday({
  required String calendarId,
  required String timeZone,
  required DateTime day,
  required DateTime today,
  String title = '',
}) {
  final draft = EventDraft(
    calendarId: calendarId,
    start: day,
    end: day,
    timeZone: timeZone,
    allDay: true,
    title: title,
    busy: false,
    kind: birthdayKind,
  );
  setBirthDate(draft, day, year: null, firstYear: today.year);
  return draft;
}

/// Gives a birthday its [day], of which only the month and the day count, and the
/// [year] of birth. Without one it starts in [firstYear].
void setBirthDate(EventDraft draft, DateTime day, {required int? year, required int firstYear}) {
  final start = dayInYear(day, year ?? firstYear);
  draft
    ..birthYear = year
    ..start = start
    ..end = start
    ..rrule = _isLeapDay(day) ? _leapDayRule : 'FREQ=YEARLY';
}

/// The month and day of [day] in [year]. 29 February goes to the last year that had one.
DateTime dayInYear(DateTime day, int year) {
  var leapYear = year;
  while (_isLeapDay(day) && !_isLeapDay(DateTime.utc(leapYear, 2, 29))) {
    leapYear--;
  }
  return DateTime.utc(leapYear, day.month, day.day);
}

/// Whether someone can be born on the month and day of [day] in [year].
bool existsInYear(DateTime day, int year) => dayInYear(day, year).year == year;

bool _isLeapDay(DateTime day) => day.month == DateTime.february && day.day == 29;

/// Like "Born in 1990, turns 37", or null without a year. [birthday] has the start of the
/// year that is shown.
String? ageInWords(Event birthday) {
  final birthYear = birthday.birthYear;
  if (birthYear == null) return null;
  final age = readDayOrClockTime(birthday.start).year - birthYear;
  return age < 1 ? 'Born in $birthYear' : 'Born in $birthYear, turns $age';
}

/// The [changes] to all of a [birthday], written for the [occurrence] that the person
/// opened. The service moves the series by as much as that one moves.
Map<String, Object?> changesForOccurrence(
  Event birthday,
  Event occurrence,
  Map<String, Object?> changes,
) {
  final newStart = changes['start'] as String?;
  if (newStart == null) return changes;
  final shift = readDayOrClockTime(newStart).difference(readDayOrClockTime(birthday.start));
  final start = readDayOrClockTime(occurrence.start).add(shift);
  return {...changes, 'start': writeDay(start), 'end': writeDay(addDays(start, 1))};
}
