// Repeating events of the demo: what the service does in store/series.py, but
// only as much as a person can see in the demo.
import 'calendar_api.dart';
import 'days.dart';
import 'demo_repeats.dart';
import 'event_draft.dart';
import 'models.dart';
import 'repeat_rule.dart';

class DemoSeries {
  DemoSeries(this.events);

  /// The demo's events by id. Changed occurrences are in here too.
  final Map<String, Event> events;

  /// The occurrences that were deleted or changed, by the id of their series.
  final _missingOccurrences = <String, Set<String>>{};

  /// [series] once for each time it happens until [lastDay].
  List<Event> occurrencesOf(Event series, DateTime lastDay) {
    final rule = RepeatRule.read(series.rrule!)!;
    final missing = _missingOccurrences[series.id] ?? const <String>{};
    final occurrences = <Event>[];
    for (final start in listDemoOccurrences(rule, readDayOrClockTime(series.start), lastDay)) {
      final recurrenceId = _write(start, series);
      if (!missing.contains(recurrenceId)) occurrences.add(occurrenceOf(series, recurrenceId));
    }
    return occurrences;
  }

  /// True while the series of a changed occurrence still happens at its time.
  bool isStillPartOfSeries(Event occurrence) {
    final series = events[occurrence.seriesId];
    if (series == null || series.rrule == null) return false;
    final time = readDayOrClockTime(occurrence.recurrenceId!);
    final starts = listDemoOccurrences(
      RepeatRule.read(series.rrule!)!,
      readDayOrClockTime(series.start),
      dayOf(time),
    );
    return starts.contains(time);
  }

  /// The series with the start and end of one occurrence.
  Event occurrenceOf(Event series, String recurrenceId) {
    final length = readDayOrClockTime(series.end).difference(readDayOrClockTime(series.start));
    return _with(series, {
      'start': recurrenceId,
      'end': _write(readDayOrClockTime(recurrenceId).add(length), series),
    });
  }

  Event change(Event series, EventScope scope, Map<String, Object?> changes) {
    final changed = _with(occurrenceOf(series, scope.recurrenceId), changes);
    switch (scope.covers) {
      case RepeatScope.one:
        _missingOccurrences.putIfAbsent(series.id, () => {}).add(scope.recurrenceId);
        return _save(
          _with(changed, {
            'id': newEventId(),
            'revision': 1,
            'rrule': null,
            'series_id': series.id,
            'recurrence_id': scope.recurrenceId,
          }),
        );
      case RepeatScope.following:
        if (scope.recurrenceId == series.start) return _changeAll(series, scope, changed);
        final rule = _ruleForTheRest(series, scope.recurrenceId, changed.rrule);
        _endBefore(series, scope.recurrenceId);
        final laterSeries = _save(
          _with(changed, {'id': newEventId(), 'revision': 1, 'rrule': rule}),
        );
        _moveMissing(series, laterSeries, scope.recurrenceId);
        return laterSeries;
      case RepeatScope.all:
        return _changeAll(series, scope, changed);
    }
  }

  /// The [newRule] of the events from [recurrenceId] on. "10 times" is about the
  /// whole series, so those that were before are taken off.
  String? _ruleForTheRest(Event series, String recurrenceId, String? newRule) {
    final oldRule = RepeatRule.read(series.rrule!)!;
    final count = oldRule.count;
    if (newRule == null || count == null) return newRule;
    if (RepeatRule.read(newRule)?.count != count) return newRule;
    final start = readDayOrClockTime(series.start);
    final splitsAt = readDayOrClockTime(recurrenceId);
    final before = listDemoOccurrences(
      oldRule,
      start,
      splitsAt,
    ).where((it) => it.isBefore(splitsAt));
    return newRule.replaceFirst('COUNT=$count', 'COUNT=${count - before.length}');
  }

  /// Moves the series by as much as the occurrence was moved.
  Event _changeAll(Event series, EventScope scope, Event changed) {
    final changedStart = readDayOrClockTime(changed.start);
    final shift = changedStart.difference(readDayOrClockTime(scope.recurrenceId));
    final length = readDayOrClockTime(changed.end).difference(changedStart);
    final start = readDayOrClockTime(series.start).add(shift);
    final changedSeries = _save(
      _with(changed, {
        'start': _write(start, changed),
        'end': _write(start.add(length), changed),
        'revision': series.revision + 1,
      }),
    );
    _moveMissing(series, changedSeries, series.start);
    return changedSeries;
  }

  /// Keeps the deleted and changed occurrences of [oldSeries] away from
  /// [newSeries], which starts where [firstOccurrence] was.
  void _moveMissing(Event oldSeries, Event newSeries, String firstOccurrence) {
    final firstTime = readDayOrClockTime(firstOccurrence);
    final shift = readDayOrClockTime(newSeries.start).difference(firstTime);
    final missing = _missingOccurrences[oldSeries.id] ?? const <String>{};
    final movedMissing = <String>{};
    for (final recurrenceId in missing) {
      final time = readDayOrClockTime(recurrenceId);
      if (time.isBefore(firstTime)) continue;
      final movedId = _write(time.add(shift), newSeries);
      movedMissing.add(movedId);
      _moveChangedOccurrence(oldSeries.id, recurrenceId, newSeries.id, movedId);
    }
    _missingOccurrences[newSeries.id] = movedMissing;
  }

  void _moveChangedOccurrence(
    String oldSeriesId,
    String oldRecurrenceId,
    String newSeriesId,
    String newRecurrenceId,
  ) {
    for (final event in events.values.toList()) {
      if (event.seriesId == oldSeriesId && event.recurrenceId == oldRecurrenceId) {
        _save(_with(event, {'series_id': newSeriesId, 'recurrence_id': newRecurrenceId}));
      }
    }
  }

  /// Deletes one occurrence, or it and the following.
  void delete(Event series, EventScope scope) {
    if (scope.covers == RepeatScope.one) {
      _missingOccurrences.putIfAbsent(series.id, () => {}).add(scope.recurrenceId);
    } else {
      _endBefore(series, scope.recurrenceId);
    }
  }

  /// Brings back one deleted occurrence.
  Event restore(Event series, String recurrenceId) {
    _missingOccurrences[series.id]?.remove(recurrenceId);
    return series;
  }

  void _endBefore(Event series, String recurrenceId) {
    final rule = RepeatRule.read(series.rrule!)!;
    final endedRule = RepeatRule(
      unit: rule.unit,
      interval: rule.interval,
      weekdays: rule.weekdays,
      monthDay: rule.monthDay,
      weekOfMonth: rule.weekOfMonth,
      weekStart: rule.weekStart,
      until: addDays(dayOf(readDayOrClockTime(recurrenceId)), -1),
    );
    _save(_with(series, {'rrule': endedRule.write(), 'revision': series.revision + 1}));
  }

  Event _save(Event event) => events[event.id] = event;

  Event _with(Event event, Map<String, Object?> changes) =>
      Event.fromJson({...event.toJson(), ...changes});

  String _write(DateTime time, Event event) => event.allDay ? writeDay(time) : writeClockTime(time);
}
