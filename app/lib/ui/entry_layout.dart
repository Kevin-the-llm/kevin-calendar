// Where entries go in the day columns, without drawing anything.
import '../data/calendar_data.dart';
import '../data/days.dart';

/// Shorter entries are drawn this long, so their title can be read.
const _shortestDrawn = Duration(minutes: 25);

/// An entry in one day's column. Entries at the same time stand side by side.
class PlacedEntry {
  const PlacedEntry(this.entry, this.start, this.end, this.lane, this.laneCount);

  final CalendarEntry entry;

  /// The part of the day it takes, from 00:00.
  final Duration start, end;

  /// Its place among [laneCount] entries side by side, from 0.
  final int lane, laneCount;
}

/// Places the timed entries of one day. [entries] is sorted by start.
List<PlacedEntry> placeInDay(DateTime day, List<CalendarEntry> entries) {
  final placed = <PlacedEntry>[];
  // Entries that touch each other in time, and the end of each lane of them.
  var group = <(CalendarEntry, Duration, Duration, int)>[];
  var laneEnds = <Duration>[];
  var groupEnd = Duration.zero;

  void closeGroup() {
    for (final (entry, start, end, lane) in group) {
      placed.add(PlacedEntry(entry, start, end, lane, laneEnds.length));
    }
    group = [];
    laneEnds = [];
  }

  for (final entry in entries) {
    if (entry.isLong || !entry.isOn(day)) continue;
    final (start, end) = _partOfDay(day, entry);
    if (start >= groupEnd) closeGroup();
    var lane = laneEnds.indexWhere((laneEnd) => laneEnd <= start);
    if (lane == -1) {
      lane = laneEnds.length;
      laneEnds.add(end);
    } else {
      laneEnds[lane] = end;
    }
    group.add((entry, start, end, lane));
    if (end > groupEnd) groupEnd = end;
  }
  closeGroup();
  return placed;
}

/// The part of [day] that an entry is drawn over.
(Duration, Duration) _partOfDay(DateTime day, CalendarEntry entry) {
  var start = entry.start.difference(day);
  var end = entry.end.difference(day);
  if (start < Duration.zero) start = Duration.zero;
  if (end < start + _shortestDrawn) end = start + _shortestDrawn;
  if (end > oneDay) end = oneDay;
  if (start > oneDay - _shortestDrawn) start = oneDay - _shortestDrawn;
  return (start, end);
}

/// A bar over one or more days: above the hours, or in a week of the month.
class PlacedBar {
  const PlacedBar(this.entry, this.firstColumn, this.columnAfter, this.row);

  final CalendarEntry entry;

  /// The columns it covers.
  final int firstColumn, columnAfter;

  /// Its row from the top, from 0.
  final int row;
}

/// Places entries over a row of [days], each in the first row with room.
/// [entries] is sorted by start. A short one is only on the day it starts.
List<PlacedBar> placeBars(List<DateTime> days, List<CalendarEntry> entries) {
  final bars = <PlacedBar>[];
  // The columns that are taken in each row.
  final takenColumns = <Set<int>>[];
  for (final entry in entries) {
    final firstColumn = days.indexWhere(entry.isLong ? entry.isOn : entry.startsOn);
    if (firstColumn == -1) continue;
    final columnAfter = entry.isLong ? days.lastIndexWhere(entry.isOn) + 1 : firstColumn + 1;
    final columns = {for (var column = firstColumn; column < columnAfter; column++) column};
    var row = takenColumns.indexWhere((taken) => taken.intersection(columns).isEmpty);
    if (row == -1) {
      row = takenColumns.length;
      takenColumns.add({});
    }
    takenColumns[row].addAll(columns);
    bars.add(PlacedBar(entry, firstColumn, columnAfter, row));
  }
  return bars;
}

/// Places everything in one week of the month, the long entries on top.
List<PlacedBar> placeInWeek(List<DateTime> days, List<CalendarEntry> entries) {
  final longEntries = entries.where((entry) => entry.isLong);
  final shortEntries = entries.where((entry) => !entry.isLong);
  return placeBars(days, [...longEntries, ...shortEntries]);
}
