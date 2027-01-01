// Gives the widgets on a phone's home screen what they show. Android draws them
// without Dart (HomeWidgets.kt), so they also work with the app closed.
import 'dart:async';
import 'dart:convert';

import '../data/calendar_data.dart';
import '../data/days.dart';
import '../ui/dates.dart';
import 'channel.dart';

/// The months that the month widget can go to, around the one that today is in.
const _monthsBack = 1;
const _monthsAhead = 6;

/// One refresh changes the calendar several times.
const _waitForMoreChanges = Duration(seconds: 1);

/// What the widgets show, as JSON with the words ready to draw.
/// WidgetCalendar.kt reads it.
Map<String, Object?> widgetCalendar(CalendarData data) {
  final firstMonth = addMonths(data.today, -_monthsBack);
  final monthAfter = addMonths(data.today, _monthsAhead + 1);
  final timeWords = TimeWords.of(data.settings.timeFormat);
  return {
    'time_zone': data.settings.timeZone,
    'week_start': data.settings.weekStart,
    'first_month': writeDay(firstMonth),
    'month_after': writeDay(monthAfter),
    'entries': [
      for (final entry in data.entriesBetween(firstMonth, monthAfter))
        // A widget can't strike out what was declined or cancelled, so it leaves it out.
        if (!entry.instance.isOff) _writeEntry(entry, timeWords),
    ],
  };
}

Map<String, Object?> _writeEntry(CalendarEntry entry, TimeWords timeWords) {
  final firstDay = dayOf(entry.start);
  final nextDay = addDays(firstDay, 1);
  return {
    'title': entry.title,
    'details': timeWords.entryTimeAndPlace(entry),
    'colour': entry.colour,
    // A tap on a task only opens its day. Dart finds events by their id, not tasks.
    'event_id': entry.isTask ? null : entry.instance.eventId,
    'start': entry.instance.start.millisecondsSinceEpoch,
    'is_long': entry.isLong,
    'first_day': writeDay(firstDay),
    // A short event is only drawn on the day that it starts, as in the schedule.
    'day_after': writeDay(entry.isLong ? _dayAfter(entry) : nextDay),
    // An open task stays until its day is over.
    'over_at': writeClockTime(entry.isTask ? nextDay : entry.end),
  };
}

/// The day after the last one that a long [entry] is on.
DateTime _dayAfter(CalendarEntry entry) {
  final lastDay = dayOf(entry.end);
  return lastDay == entry.end ? lastDay : addDays(lastDay, 1);
}

/// Shows the calendar on the home screen again each time it changes.
class HomeWidgets {
  HomeWidgets(this.data) {
    data.addListener(_showSoon);
  }

  final CalendarData data;
  Timer? _timer;

  /// What the widgets have now. Null before the first time.
  String? _shownText;

  void stop() {
    data.removeListener(_showSoon);
    _timer?.cancel();
  }

  void _showSoon() {
    _timer?.cancel();
    _timer = Timer(_waitForMoreChanges, show);
  }

  Future<void> show() async {
    _timer?.cancel();
    // Nothing is loaded yet. The widgets keep what they have.
    if (data.calendars.isEmpty) return;
    final text = jsonEncode(widgetCalendar(data));
    if (text == _shownText) return;
    _shownText = text;
    try {
      await platformChannel.invokeMethod<void>('showOnWidgets', {'calendar': text});
    } on Exception {
      // As on a full phone. The next change tries again.
      _shownText = null;
    }
  }
}
