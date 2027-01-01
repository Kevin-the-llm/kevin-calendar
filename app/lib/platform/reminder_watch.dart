// Keeps the reminders of a phone or an open page up to date.
import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/calendar_data.dart';
import '../data/reminders.dart';
import '../ui/dates.dart';
import '../ui/reminder_words.dart';
import 'browser_notices.dart';
import 'channel.dart';

/// How far ahead reminders are planned. An hourly job on the phone, or this
/// class on an open page, plans the rest in time.
const _daysPlanned = 14;
const _mostPlanned = 50;

/// A reminder that is due while it is being planned still has to come.
const _lateBy = Duration(minutes: 2);

const _planAgainAfter = Duration(hours: 1);
const snoozeLength = Duration(minutes: 10);

/// A reminder with the words to show, ready for a time without the app.
class PlannedReminder {
  const PlannedReminder({
    required this.key,
    required this.at,
    required this.eventId,
    required this.start,
    required this.overAt,
    required this.title,
    required this.text,
  });

  final String key;
  final DateTime at;
  final String eventId;

  /// The start as the app has it, to find the event again. An all-day event
  /// has a day there, not a moment.
  final DateTime start;

  /// The moment from which it is too late to remind the person.
  final DateTime overAt;
  final String title;
  final String text;

  Map<String, Object> toJson() => {
    'key': key,
    'at': at.millisecondsSinceEpoch,
    'event_id': eventId,
    'start': start.millisecondsSinceEpoch,
    'over_at': overAt.millisecondsSinceEpoch,
    'title': title,
    'text': text,
  };
}

/// What reminds the person when it is time.
abstract class Ringer {
  /// Replaces what was planned before.
  Future<void> plan(List<PlannedReminder> reminders);
}

/// Plans the reminders again each time the calendar changes.
class ReminderWatch {
  ReminderWatch(this.data, this.ringer) {
    data.addListener(plan);
    _timer = Timer.periodic(_planAgainAfter, (_) => plan());
    plan();
  }

  final CalendarData data;
  final Ringer ringer;
  late final Timer _timer;

  /// Null before the first plan, which also replaces what an earlier run left.
  List<String>? _plannedKeys;

  void stop() {
    data.removeListener(plan);
    _timer.cancel();
  }

  Future<void> plan() async {
    final now = data.now;
    final reminders = data.remindersBetween(
      now.subtract(_lateBy),
      now.add(const Duration(days: _daysPlanned)),
    );
    // Null until there is something to go by.
    if (reminders == null) return;
    final planned = [for (final reminder in reminders.take(_mostPlanned)) _write(reminder)];
    // The words too, for a new title or place.
    final keys = [for (final it in planned) '${it.key} ${it.title} ${it.text}'];
    if (listEquals(keys, _plannedKeys)) return;
    _plannedKeys = keys;
    try {
      await ringer.plan(planned);
    } on Exception {
      // As on a full phone. The next change or the next hour tries again.
      _plannedKeys = null;
    }
  }

  PlannedReminder _write(Reminder reminder) {
    final entry = reminder.entry;
    return PlannedReminder(
      key: reminder.key,
      at: reminder.at,
      eventId: entry.instance.eventId,
      start: entry.instance.start,
      overAt: reminder.overAt,
      title: entry.title,
      text: reminderText(entry, data.dayAt(reminder.at), TimeWords.of(data.settings.timeFormat)),
    );
  }
}

/// Hands the plan to the phone, which rings also when the app is closed.
/// Reminders.kt and Reminders.swift do the rest.
class PhoneRinger implements Ringer {
  const PhoneRinger();

  @override
  Future<void> plan(List<PlannedReminder> reminders) =>
      platformChannel.invokeMethod<void>('planReminders', {
        'reminders': [for (final reminder in reminders) reminder.toJson()],
      });
}

/// Rings while the page is open: as a notice of the browser when the person
/// allowed those, else in the page itself.
class PageRinger extends ChangeNotifier implements Ringer {
  PageRinger({DateTime Function()? now}) : _now = now ?? DateTime.now;

  final DateTime Function() _now;
  final _rungKeys = <String>{};
  final _snoozed = <PlannedReminder, DateTime>{};
  List<PlannedReminder> _planned = const [];
  Timer? _timer;

  /// What the page shows now.
  final shown = <PlannedReminder>[];

  @override
  Future<void> plan(List<PlannedReminder> reminders) async {
    _planned = reminders;
    _ring();
  }

  void dismiss(PlannedReminder reminder) {
    shown.remove(reminder);
    notifyListeners();
  }

  void snooze(PlannedReminder reminder) {
    _snoozed[reminder] = _now().add(snoozeLength);
    dismiss(reminder);
    _ring();
  }

  /// Shows what is due, and waits for the next.
  void _ring() {
    final now = _now();
    for (final reminder in _planned) {
      if (reminder.at.isAfter(now) || !_rungKeys.add(reminder.key)) continue;
      _show(reminder);
    }
    final snoozedAndDue = [
      for (final MapEntry(key: reminder, value: at) in _snoozed.entries)
        if (!at.isAfter(now)) reminder,
    ];
    for (final reminder in snoozedAndDue) {
      _snoozed.remove(reminder);
      _show(reminder);
    }
    _waitForNext(now);
  }

  void _show(PlannedReminder reminder) {
    if (showBrowserNotice(reminder.title, reminder.text, reminder.key)) return;
    shown.add(reminder);
    notifyListeners();
  }

  void _waitForNext(DateTime now) {
    _timer?.cancel();
    DateTime? next;
    for (final at in [..._planned.map((reminder) => reminder.at), ..._snoozed.values]) {
      if (at.isAfter(now) && (next == null || at.isBefore(next))) next = at;
    }
    if (next != null) _timer = Timer(next.difference(now), _ring);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
