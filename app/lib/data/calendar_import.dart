// Bringing a file in, step by step: look inside, choose where each calendar
// goes, and let home do it.
import 'package:flutter/foundation.dart';

import 'calendar_data.dart';
import 'calendar_file.dart';
import 'models.dart';

/// Where a calendar of the file goes.
sealed class ImportTarget {
  const ImportTarget();
}

/// Into a new calendar with the same name.
class NewCalendarTarget extends ImportTarget {
  const NewCalendarTarget();
}

/// Into one that the person has.
class OldCalendarTarget extends ImportTarget {
  const OldCalendarTarget(this.calendarId);

  final String calendarId;

  @override
  bool operator ==(Object other) => other is OldCalendarTarget && other.calendarId == calendarId;

  @override
  int get hashCode => calendarId.hashCode;
}

/// Nowhere.
class NoTarget extends ImportTarget {
  const NoTarget();
}

/// One file on its way in. Tells its listeners when something is different.
class CalendarImport extends ChangeNotifier {
  CalendarImport(this.data, this.file, {required this.pickColour});

  final CalendarData data;
  final CalendarFile file;

  /// Picks the colour for a new calendar whose file has none.
  final String Function(List<Calendar> calendars) pickColour;

  /// Empty until [lookInside] is done.
  List<FoundCalendar> found = const [];

  /// One for each of [found].
  List<ImportTarget> targets = const [];

  /// Null until the import starts.
  ImportReport? report;

  bool _isClosed = false;

  @override
  void dispose() {
    _isClosed = true;
    super.dispose();
  }

  void _notify() {
    if (!_isClosed) notifyListeners();
  }

  /// Asks home what is in the file. Throws like the calls of the CalendarApi.
  Future<void> lookInside() async {
    found = await data.api.lookInside(file);
    targets = [for (final calendar in found) _proposeTarget(calendar)];
    _notify();
  }

  /// The calendar with the same name, so that a file that comes in again
  /// doesn't make a second one.
  ImportTarget _proposeTarget(FoundCalendar calendar) {
    for (final own in ownCalendars) {
      if (own.name == calendar.name) return OldCalendarTarget(own.id);
    }
    return const NewCalendarTarget();
  }

  /// The calendars that events can go into.
  Iterable<Calendar> get ownCalendars => data.calendars.where((it) => it.role == 'owner');

  void choose(int index, ImportTarget target) {
    targets = [...targets]..[index] = target;
    _notify();
  }

  /// How many events are in the calendars that come in.
  int get chosenCount {
    var count = 0;
    for (final (index, calendar) in found.indexed) {
      if (targets[index] is! NoTarget) count += calendar.eventCount;
    }
    return count;
  }

  /// Brings everything in. After an error it can be called again: what is
  /// already in is not added twice.
  Future<void> run() async {
    final calendarIds = <int, String>{};
    for (final (index, target) in targets.indexed) {
      switch (target) {
        case NewCalendarTarget():
          final calendarId = await _makeCalendar(found[index]);
          // For another try after an error.
          choose(index, OldCalendarTarget(calendarId));
          calendarIds[index] = calendarId;
        case OldCalendarTarget(:final calendarId):
          calendarIds[index] = calendarId;
        case NoTarget():
          break;
      }
    }
    var total = ImportReport(total: chosenCount);
    do {
      report = total;
      _notify();
      total = total.followedBy(await data.api.importFile(file, calendarIds, startAt: total.done));
    } while (!total.isFinished);
    await data.refresh();
    report = total;
    _notify();
  }

  Future<String> _makeCalendar(FoundCalendar calendar) async {
    final made = await data.createCalendar(
      calendar.name,
      calendar.colour ?? pickColour(data.calendars),
      description: calendar.description,
      timeZone: calendar.timeZone,
    );
    return made.id;
  }
}
