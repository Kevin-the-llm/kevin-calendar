// What the calendar screens show: the settings, the calendars, and what happens
// on the days that were looked at.
import 'package:flutter/foundation.dart';

import 'calendar_api.dart';
import 'days.dart';
import 'home_http.dart';
import 'models.dart';
import 'zone_clock.dart';

/// The service answers at most 400 days at once.
const _mostMonthsPerCall = 12;

/// One time that an event happens, in the person's own zone.
class CalendarEntry {
  const CalendarEntry({
    required this.instance,
    required this.calendar,
    required this.start,
    required this.end,
  });

  final Instance instance;
  final Calendar calendar;

  /// Clock times, as in days.dart. For an all-day event they are days, and
  /// [end] is the day after the last one.
  final DateTime start, end;

  String get title => instance.title.isEmpty ? '(No title)' : instance.title;

  String get colour => instance.colour ?? calendar.colour;

  /// Drawn in the row above the hours: a whole day or longer.
  bool get isLong => instance.allDay || end.difference(start) >= oneDay;

  bool startsOn(DateTime day) => dayOf(start) == day;

  /// True when any part of it falls on [day].
  bool isOn(DateTime day) {
    final startsBeforeNextDay = start.isBefore(addDays(day, 1));
    final hasNoLength = !end.isAfter(start);
    return startsBeforeNextDay && (hasNoLength ? !start.isBefore(day) : end.isAfter(day));
  }
}

class CalendarData extends ChangeNotifier {
  CalendarData(this.api, {required this.onSignInNeeded, DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final CalendarApi api;
  final VoidCallback onSignInNeeded;
  final DateTime Function() _now;

  Settings settings = const Settings();
  List<Calendar> calendars = const [];

  /// True after a call failed because home can't be reached.
  bool cantReachHome = false;

  /// Null until the first answer. The device's own zone does until then.
  ZoneClock? _zoneClock;
  String? _timeZone;

  /// For the second row of hours, when the settings ask for one.
  ZoneClock? _secondaryZoneClock;

  /// What happens in each month that was loaded, by its first day.
  final _instancesByMonth = <DateTime, List<Instance>>{};

  /// The days that a screen shows now.
  DateTime? _firstDay, _dayAfter;

  /// True once [start] has loaded everything.
  bool _hasStarted = false;

  bool _isClosed = false;

  /// The time on the person's clock.
  DateTime get clockNow {
    final now = _now();
    final zoneClock = _zoneClock;
    if (zoneClock != null) return zoneClock.clockTimeAt(now);
    return now.toUtc().add(now.timeZoneOffset);
  }

  DateTime get today => dayOf(clockNow);

  /// Loads everything that the shown days need. Also a new try after home could
  /// not be reached.
  Future<void> start() => _callHome(() async {
    await _useSettings(await api.settings());
    calendars = await api.calendars();
    await _loadShownDays();
    _hasStarted = true;
  });

  /// Saves the settings named in [changes], by their API names. Unlike the
  /// other calls it throws, so the settings screen can say what went wrong.
  Future<void> changeSettings(Map<String, Object?> changes) async {
    await _useSettings(await api.changeSettings(changes));
    await _loadShownDays();
    if (!_isClosed) notifyListeners();
  }

  Future<void> _useSettings(Settings newSettings) async {
    if (newSettings.timeZone != _timeZone) {
      final timeZone = newSettings.timeZone;
      final offsets = await api.zoneOffsets(timeZone, _yearsFromNow(-5), _yearsFromNow(14));
      _zoneClock = ZoneClock(offsets);
      _timeZone = timeZone;
      // The service lists days in the person's zone, so they moved.
      _instancesByMonth.clear();
    }
    final secondaryTimeZone = newSettings.secondaryTimeZone;
    if (secondaryTimeZone == null) {
      _secondaryZoneClock = null;
    } else if (secondaryTimeZone != settings.secondaryTimeZone || _secondaryZoneClock == null) {
      final offsets = await api.zoneOffsets(
        secondaryTimeZone,
        _yearsFromNow(-5),
        _yearsFromNow(14),
      );
      _secondaryZoneClock = ZoneClock(offsets);
    }
    settings = newSettings;
  }

  /// How far the clocks of the second zone are ahead on [day]. Null when the
  /// person has no second zone.
  Duration? secondaryZoneIsAheadBy(DateTime day) {
    final zoneClock = _zoneClock, secondaryZoneClock = _secondaryZoneClock;
    if (zoneClock == null || secondaryZoneClock == null) return null;
    final noon = day.add(const Duration(hours: 12));
    return secondaryZoneClock.clockTimeAt(noon).difference(zoneClock.clockTimeAt(noon));
  }

  DateTime _yearsFromNow(int years) => DateTime.utc(_now().year + years);

  /// Shows the days from [firstDay] until before [dayAfter], and loads what is
  /// missing.
  Future<void> show(DateTime firstDay, DateTime dayAfter) {
    _firstDay = firstDay;
    _dayAfter = dayAfter;
    // The first try failed, so the settings and calendars are missing too.
    if (cantReachHome && !_hasStarted) return start();
    return _callHome(_loadShownDays);
  }

  /// Loads the shown days again, after a change.
  Future<void> refresh() => _callHome(() async {
    calendars = await api.calendars();
    await _loadShownDays(again: true);
  });

  /// Calls that change an event throw when they fail. The screen that made the
  /// change says why. The shown days are loaded again after each.
  Future<Event> createEvent(Event event) async => _thenRefresh(await api.createEvent(event));

  /// Changes [event], which the person opened from [instance]. [covers] says
  /// what else changes when it repeats.
  Future<Event> changeEvent(
    Event event,
    Map<String, Object?> changes, {
    Instance? instance,
    RepeatScope covers = RepeatScope.one,
  }) async {
    final seriesId = instance?.seriesId;
    final isEventOfItsOwn = event.id != seriesId;
    if (seriesId == null || (isEventOfItsOwn && covers == RepeatScope.one)) {
      return _thenRefresh(await api.changeEvent(event.id, event.revision, changes));
    }
    // An occurrence that was changed by itself has a revision of its own.
    final series = isEventOfItsOwn ? await api.event(seriesId) : event;
    final scope = EventScope(covers, instance!.recurrenceId!);
    return _thenRefresh(await api.changeEvent(seriesId, series.revision, changes, scope: scope));
  }

  /// Deletes what [instance] shows, and what [covers] says when it repeats.
  /// Returns what brings it back.
  Future<Future<void> Function()> deleteEvent(
    Instance instance, {
    RepeatScope covers = RepeatScope.one,
  }) async {
    final undo = await _delete(instance, covers);
    await refresh();
    return () async {
      await undo();
      await refresh();
    };
  }

  Future<Future<void> Function()> _delete(Instance instance, RepeatScope covers) async {
    final eventId = instance.eventId;
    final seriesId = instance.seriesId;
    if (seriesId == null || (eventId != seriesId && covers == RepeatScope.one)) {
      await api.deleteEvent(eventId);
      return () => api.restoreEvent(eventId);
    }
    final recurrenceId = instance.recurrenceId!;
    final series = await api.event(seriesId);
    if (covers == RepeatScope.all ||
        (covers == RepeatScope.following && recurrenceId == series.start)) {
      await api.deleteEvent(seriesId);
      return () => api.restoreEvent(seriesId);
    }
    await api.deleteEvent(seriesId, scope: EventScope(covers, recurrenceId));
    if (covers == RepeatScope.one) {
      return () => api.restoreEvent(seriesId, recurrenceId: recurrenceId);
    }
    // The series ended early, so it gets its old rule back.
    return () async {
      final endedSeries = await api.event(seriesId);
      final scope = EventScope(RepeatScope.all, series.start);
      final changes = {'rrule': series.rrule};
      await api.changeEvent(seriesId, endedSeries.revision, changes, scope: scope);
    };
  }

  Future<Event> _thenRefresh(Event event) async {
    await refresh();
    return event;
  }

  /// Where a new event goes unless the person picks another calendar.
  Calendar? get defaultCalendar {
    for (final calendar in calendars) {
      if (calendar.role == 'owner' && calendar.shown) return calendar;
    }
    return calendars.isEmpty ? null : calendars.first;
  }

  Future<void> setShown(Calendar calendar, bool shown) => _callHome(() async {
    final changed = await api.changeMyCalendar(calendar.id, {'shown': shown});
    calendars = [for (final it in calendars) it.id == changed.id ? changed : it];
  });

  /// What happens from [firstDay] until before [dayAfter], in calendars that
  /// are ticked. The earliest is first, and the longest of those.
  List<CalendarEntry> entriesBetween(DateTime firstDay, DateTime dayAfter) {
    final calendarsById = {for (final calendar in calendars) calendar.id: calendar};
    final entries = <CalendarEntry>[];
    // An event over the end of a month is in both months.
    final seen = <(String, DateTime)>{};
    for (final month in _monthsBetween(firstDay, dayAfter)) {
      for (final instance in _instancesByMonth[month] ?? const <Instance>[]) {
        final calendar = calendarsById[instance.calendarId];
        if (calendar == null || !calendar.shown) continue;
        if (!seen.add((instance.eventId, instance.start))) continue;
        final entry = _makeEntry(instance, calendar);
        if (_isBetween(entry, firstDay, dayAfter)) entries.add(entry);
      }
    }
    entries.sort(_compareEntries);
    return entries;
  }

  CalendarEntry _makeEntry(Instance instance, Calendar calendar) {
    final zoneClock = _zoneClock;
    if (instance.allDay || zoneClock == null) {
      return CalendarEntry(
        instance: instance,
        calendar: calendar,
        start: instance.start,
        end: instance.end,
      );
    }
    return CalendarEntry(
      instance: instance,
      calendar: calendar,
      start: zoneClock.clockTimeAt(instance.start),
      end: zoneClock.clockTimeAt(instance.end),
    );
  }

  bool _isBetween(CalendarEntry entry, DateTime firstDay, DateTime dayAfter) {
    if (!entry.start.isBefore(dayAfter)) return false;
    return entry.end.isAfter(firstDay) || !entry.start.isBefore(firstDay);
  }

  int _compareEntries(CalendarEntry first, CalendarEntry second) {
    final byStart = first.start.compareTo(second.start);
    if (byStart != 0) return byStart;
    if (first.isLong != second.isLong) return first.isLong ? -1 : 1;
    final byEnd = second.end.compareTo(first.end);
    if (byEnd != 0) return byEnd;
    return first.instance.eventId.compareTo(second.instance.eventId);
  }

  /// Loads the shown months that are missing, or all of them [again].
  Future<void> _loadShownDays({bool again = false}) async {
    final firstDay = _firstDay, dayAfter = _dayAfter;
    if (firstDay == null || dayAfter == null || _zoneClock == null) return;
    final months = _monthsBetween(firstDay, dayAfter);
    if (again) {
      _instancesByMonth.removeWhere((month, _) => !months.contains(month));
    } else {
      months.removeWhere(_instancesByMonth.containsKey);
    }
    if (months.isEmpty) return;
    final monthAfterLast = addMonths(months.last, 1);
    var month = months.first;
    while (month.isBefore(monthAfterLast)) {
      var monthAfter = addMonths(month, _mostMonthsPerCall);
      if (monthAfter.isAfter(monthAfterLast)) monthAfter = monthAfterLast;
      await _loadMonths(month, monthAfter);
      month = monthAfter;
    }
  }

  Future<void> _loadMonths(DateTime firstMonth, DateTime monthAfter) async {
    final instances = await api.instances(firstMonth, monthAfter);
    for (final month in _monthsBetween(firstMonth, monthAfter)) {
      _instancesByMonth[month] = _instancesIn(month, instances);
    }
  }

  List<Instance> _instancesIn(DateTime month, List<Instance> instances) {
    final monthAfter = addMonths(month, 1);
    final inMonth = <Instance>[];
    for (final instance in instances) {
      // A day more on both sides, because the instances are in UTC.
      final startsTooLate = instance.start.isAfter(addDays(monthAfter, 1));
      final endsTooEarly = instance.end.isBefore(addDays(month, -1));
      if (!startsTooLate && !endsTooEarly) inMonth.add(instance);
    }
    return inMonth;
  }

  List<DateTime> _monthsBetween(DateTime firstDay, DateTime dayAfter) {
    final months = <DateTime>[];
    for (var month = monthOf(firstDay); month.isBefore(dayAfter); month = addMonths(month, 1)) {
      months.add(month);
    }
    return months;
  }

  /// Makes calls, and tells the screens what came of them.
  Future<void> _callHome(Future<void> Function() call) async {
    try {
      await call();
      cantReachHome = false;
    } on SignInAgain {
      if (!_isClosed) onSignInNeeded();
    } on NotHome {
      cantReachHome = true;
    } on CalendarRefused {
      cantReachHome = true;
    }
    if (!_isClosed) notifyListeners();
  }

  @override
  void dispose() {
    _isClosed = true;
    super.dispose();
  }
}
