// Finds times at which everyone can come. All times are on the person's own
// clock, as in days.dart.
import 'days.dart';
import 'guests.dart';

/// Nobody wants to meet at night.
const _earliestHour = 8;
const _latestHour = 20;

const _step = Duration(minutes: 30);

/// One free start on each day from [firstDay], the nearest to the time of day of
/// [wanted], for something that takes [length]. At most [mostTimes].
List<DateTime> suggestStarts({
  required DateTime firstDay,
  required int dayCount,
  required DateTime wanted,
  required Duration length,
  required DateTime now,
  required List<BusyTime> busyTimes,
  int mostTimes = 4,
}) {
  final timeOfDay = wanted.difference(dayOf(wanted));
  final starts = <DateTime>[];
  for (var index = 0; index < dayCount && starts.length < mostTimes; index++) {
    final day = addDays(firstDay, index);
    final start = _findNearestFree(day.add(timeOfDay), length, now, busyTimes);
    if (start != null) starts.add(start);
  }
  return starts;
}

/// Whether nobody is busy for [length] from [start].
bool isFree(DateTime start, Duration length, List<BusyTime> busyTimes) {
  final end = start.add(length);
  return !busyTimes.any((busyTime) => busyTime.overlaps(start, end));
}

/// The free start nearest to [wanted] on the same day, or null.
DateTime? _findNearestFree(
  DateTime wanted,
  Duration length,
  DateTime now,
  List<BusyTime> busyTimes,
) {
  final day = dayOf(wanted);
  final latest = day.add(const Duration(hours: _latestHour));
  DateTime? nearest;
  var start = day.add(const Duration(hours: _earliestHour));
  while (!start.isAfter(latest)) {
    final isPossible = start.isAfter(now) && isFree(start, length, busyTimes);
    if (isPossible && (nearest == null || _isNearer(start, nearest, wanted))) nearest = start;
    start = start.add(_step);
  }
  return nearest;
}

bool _isNearer(DateTime time, DateTime other, DateTime wanted) =>
    time.difference(wanted).abs() < other.difference(wanted).abs();
