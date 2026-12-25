// What the calendar screens show: the settings, the calendars, and what happens
// on the days around today and on those that were looked at.
//
// Home tells what changed since the last time, so that only that is loaded
// again. A phone also keeps it all in a CalendarCache.
import 'dart:async';

import 'package:flutter/foundation.dart';

import 'calendar_api.dart';
import 'calendar_cache.dart';
import 'calendar_entry.dart';
import 'days.dart';
import 'home_http.dart';
import 'kept_months.dart';
import 'live_connection.dart';
import 'models.dart';
import 'zone_clock.dart';

export 'calendar_entry.dart';

/// The service answers at most 400 days at once.
const _mostMonthsPerCall = 12;

/// The months that are always kept, around the one that today is in.
const _monthsBack = 12;
const _monthsAhead = 24;

/// Someone who changes one thing often changes the next right after it.
const _waitForMoreChanges = Duration(seconds: 2);

class CalendarData extends ChangeNotifier {
  CalendarData(this.api, {required this.onSignInNeeded, this.cache, DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final CalendarApi api;
  final VoidCallback onSignInNeeded;

  /// The phone's own copy. Null in the web app and the demo.
  final CalendarCache? cache;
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

  final _kept = KeptMonths();

  /// What [_kept] has seen of the changes at home. Null until the first answer.
  String? _cursor;

  /// The days that a screen shows now.
  DateTime? _firstDay, _dayAfter;

  /// The last thing that [_callHome] was asked to do.
  Future<void> _lastCall = Future.value();

  late final LiveConnection? _live = _makeLiveConnection();
  Timer? _changeTimer;

  bool _isClosed = false;

  /// False while nobody sees the app.
  bool _isListening = true;

  /// The time on the person's clock.
  DateTime get clockNow {
    final now = _now();
    final zoneClock = _zoneClock;
    if (zoneClock != null) return zoneClock.clockTimeAt(now);
    return now.toUtc().add(now.timeZoneOffset);
  }

  DateTime get today => dayOf(clockNow);

  /// Shows the phone's own copy, and then what is new at home.
  Future<void> start() async {
    await _readCache();
    await refresh();
    if (_isListening && !_isClosed) _live?.start(_cursor);
  }

  /// Loads what changed at home. Also a new try after home could not be reached.
  Future<void> refresh() async {
    await _callHome(_loadChanges);
    unawaited(_loadMonthsAroundToday());
  }

  LiveConnection? _makeLiveConnection() {
    final openLive = api.openLive;
    if (openLive == null) return null;
    return LiveConnection(open: openLive, onOpen: _onLiveOpen, onChange: _onChangeAtHome);
  }

  void _onLiveOpen() {
    if (cantReachHome) unawaited(refresh());
  }

  void _onChangeAtHome() {
    _changeTimer?.cancel();
    _changeTimer = Timer(_waitForMoreChanges, refresh);
  }

  /// Stops listening while nobody sees the app, which saves the battery.
  void pause() {
    _isListening = false;
    _live?.stop();
  }

  /// Goes on after [pause].
  Future<void> resume() async {
    _isListening = true;
    await refresh();
    if (_isListening && !_isClosed) _live?.start(_cursor);
  }

  Future<void> _loadChanges() async {
    final changes = await api.sync(_cursor, _firstKeptMonth, _monthAfterKept);
    await _useSettings(changes.settings);
    calendars = changes.calendars;
    if (changes.reset) {
      await _loadShownDays(again: true);
      _kept.removeWhere((month) => !_isShown(month));
      await cache?.forgetEvents();
    } else {
      _kept.replace(changes.eventIds, changes.instances);
      // The answer says nothing about the months further away.
      if (changes.eventIds.isNotEmpty) _kept.removeWhere((month) => !_isAroundToday(month));
      await _loadShownDays();
      await cache?.updateEvents(changes.eventIds, changes.events);
    }
    _cursor = changes.cursor;
    await _writeCache();
  }

  DateTime get _firstKeptMonth => addMonths(today, -_monthsBack);

  DateTime get _monthAfterKept => addMonths(today, _monthsAhead + 1);

  bool _isAroundToday(DateTime month) =>
      !month.isBefore(_firstKeptMonth) && month.isBefore(_monthAfterKept);

  bool _isShown(DateTime month) {
    final firstDay = _firstDay, dayAfter = _dayAfter;
    if (firstDay == null || dayAfter == null) return false;
    return !month.isBefore(monthOf(firstDay)) && month.isBefore(dayAfter);
  }

  /// Loads the rest of the months around today, some at a time, so that a
  /// screen never has to wait for all of them.
  Future<void> _loadMonthsAroundToday() async {
    while (!_isClosed &&
        !cantReachHome &&
        _listMissing(_firstKeptMonth, _monthAfterKept).isNotEmpty) {
      await _callHome(() async {
        final missing = _listMissing(_firstKeptMonth, _monthAfterKept);
        if (missing.isEmpty) return;
        final monthAfter = _endOfCall(missing.first, addMonths(missing.last, 1));
        _kept.put(missing.first, monthAfter, await api.instances(missing.first, monthAfter));
        await _writeCache();
      });
    }
  }

  List<DateTime> _listMissing(DateTime firstDay, DateTime dayAfter) =>
      listMonths(firstDay, dayAfter).where((month) => !_kept.has(month)).toList();

  /// Shows what the phone kept, the months around today first.
  Future<void> _readCache() async {
    final cache = this.cache;
    if (cache == null || _cursor != null) return;
    final state = await cache.readState();
    if (state == null || state.offsets.isEmpty) return;
    settings = state.settings;
    calendars = state.calendars;
    _timeZone = settings.timeZone;
    _zoneClock = ZoneClock(state.offsets);
    if (state.secondaryOffsets.isNotEmpty) _secondaryZoneClock = ZoneClock(state.secondaryOffsets);
    _cursor = state.cursor;
    final months = state.months.where(_isAroundToday).toList();
    final thisMonth = monthOf(today);
    months.sort((first, second) {
      final firstDistance = first.difference(thisMonth).abs();
      return firstDistance.compareTo(second.difference(thisMonth).abs());
    });
    for (final (index, month) in months.indexed) {
      final instances = await cache.readMonth(month);
      if (instances != null) _kept.put(month, addMonths(month, 1), instances);
      final isFirstScreenThere = index == 2;
      if (isFirstScreenThere && !_isClosed) notifyListeners();
    }
    _kept.takeChanged();
    if (!_isClosed) notifyListeners();
  }

  Future<void> _writeCache() async {
    final cache = this.cache, cursor = _cursor, zoneClock = _zoneClock;
    if (cache == null || cursor == null || zoneClock == null) return;
    for (final month in _kept.takeChanged().where(_isAroundToday)) {
      await cache.writeMonth(month, _kept.of(month));
    }
    await cache.writeState(
      CacheState(
        cursor: cursor,
        settings: settings,
        calendars: calendars,
        offsets: zoneClock.offsets,
        secondaryOffsets: _secondaryZoneClock?.offsets ?? const [],
        months: _kept.months.where(_isAroundToday).toList(),
      ),
    );
  }

  /// Saves the settings named in [changes], by their API names. Unlike the
  /// other calls it throws, so the settings screen can say what went wrong.
  Future<void> changeSettings(Map<String, Object?> changes) async {
    await _useSettings(await api.changeSettings(changes));
    await _loadShownDays();
    await _writeCache();
    if (!_isClosed) notifyListeners();
    unawaited(_loadMonthsAroundToday());
  }

  Future<void> _useSettings(Settings newSettings) async {
    if (newSettings.timeZone != _timeZone) {
      final timeZone = newSettings.timeZone;
      final offsets = await api.zoneOffsets(timeZone, _yearsFromNow(-5), _yearsFromNow(14));
      _zoneClock = ZoneClock(offsets);
      _timeZone = timeZone;
      // The service lists days in the person's zone, so they moved.
      _kept.removeWhere((_) => true);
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
  Future<void> show(DateTime firstDay, DateTime dayAfter) async {
    _firstDay = firstDay;
    _dayAfter = dayAfter;
    // The first try failed, so the settings and calendars are missing too.
    if (cantReachHome && _cursor == null) return start();
    if (_listMissing(firstDay, dayAfter).isEmpty) return;
    return _callHome(_loadShownDays);
  }

  /// One event in full, as the person opened it from [instance].
  Future<Event> event(Instance instance) async {
    // A changed occurrence is an event of its own, with its own times.
    final isOfSeries = instance.eventId == instance.seriesId;
    return api.event(instance.eventId, recurrenceId: isOfSeries ? instance.recurrenceId : null);
  }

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
    for (final instance in _kept.between(firstDay, dayAfter)) {
      final calendar = calendarsById[instance.calendarId];
      if (calendar == null || !calendar.shown) continue;
      final entry = _makeEntry(instance, calendar);
      if (entry.isBetween(firstDay, dayAfter)) entries.add(entry);
    }
    entries.sort(compareEntries);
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

  /// Loads the shown months that are missing, or all of them [again].
  Future<void> _loadShownDays({bool again = false}) async {
    final firstDay = _firstDay, dayAfter = _dayAfter;
    if (firstDay == null || dayAfter == null || _zoneClock == null) return;
    final months = again ? listMonths(firstDay, dayAfter) : _listMissing(firstDay, dayAfter);
    if (months.isEmpty) return;
    final monthAfterLast = addMonths(months.last, 1);
    var month = months.first;
    while (month.isBefore(monthAfterLast)) {
      final monthAfter = _endOfCall(month, monthAfterLast);
      _kept.put(month, monthAfter, await api.instances(month, monthAfter));
      month = monthAfter;
    }
  }

  /// Where a call that starts at [month] has to stop.
  DateTime _endOfCall(DateTime month, DateTime monthAfterLast) {
    final furthest = addMonths(month, _mostMonthsPerCall);
    return furthest.isAfter(monthAfterLast) ? monthAfterLast : furthest;
  }

  /// Makes calls after the ones before are done, so that an old answer never
  /// replaces a newer one. Tells the screens what came of them.
  Future<void> _callHome(Future<void> Function() call) {
    // An error that nothing expected must not stop the calls after it.
    final previousCall = _lastCall.catchError((Object _) {});
    return _lastCall = previousCall.then((_) => _callHomeNow(call));
  }

  Future<void> _callHomeNow(Future<void> Function() call) async {
    if (_isClosed) return;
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
    _changeTimer?.cancel();
    _live?.stop();
    super.dispose();
  }
}
