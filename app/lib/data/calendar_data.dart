// What the calendar screens show: the settings, the calendars, and what happens
// on the days around today and on those that were looked at.
//
// Home tells what changed since the last time, so that only that is loaded
// again. A phone also keeps it all in a CalendarCache.
import 'dart:async';

import 'package:flutter/foundation.dart';

import 'birthdays.dart';
import 'calendar_api.dart';
import 'calendar_cache.dart';
import 'calendar_entry.dart';
import 'days.dart';
import 'event_draft.dart';
import 'home_http.dart';
import 'kept_months.dart';
import 'kept_tasks.dart';
import 'kevin.dart';
import 'live_connection.dart';
import 'models.dart';
import 'outbox.dart';
import 'pending_change.dart';
import 'reminders.dart';
import 'title_suggestions.dart';
import 'word_search.dart';
import 'zone_clock.dart';

export 'calendar_entry.dart';

/// The service answers at most 400 days at once.
const _mostMonthsPerCall = 12;

/// The months that are always kept, around the one that today is in.
const _monthsBack = 12;
const _monthsAhead = 24;

/// The space that a task with a time gets between the hours.
const _taskLength = Duration(minutes: 30);

/// How far ahead a phone loads the tasks for its home screen.
const _taskDaysAhead = 31;

/// Tasks are drawn like the events of this calendar. They change by calls of their own.
const _tasksCalendar = Calendar(id: 'tasks', name: 'Tasks', colour: 'green', role: Role.read);

/// Someone who changes one thing often changes the next right after it.
const _waitForMoreChanges = Duration(seconds: 2);

/// Where a change is now.
enum Saved {
  atHome,

  /// The phone sends it when home can be reached.
  onPhone,

  /// Someone else changed the same thing, so nothing is saved until the person
  /// has chosen.
  asksFirst,
}

/// What a search found, the nearest to now first.
class FoundEntries {
  const FoundEntries({required this.upcoming, required this.earlier, required this.isFromHome});

  final List<CalendarEntry> upcoming, earlier;

  /// False when only what the app has was searched.
  final bool isFromHome;
}

/// An event whose guests don't know yet how it is now.
class Untold {
  const Untold(this.eventId, this.guestCount, {this.isCancelled = false});

  final String eventId;
  final int guestCount;

  /// True when all of it was deleted.
  final bool isCancelled;
}

/// Something in the trash, with its times in the person's own zone.
class TrashEntry {
  const TrashEntry({required this.deleted, required this.entry, required this.deletedAt});

  final DeletedEvent deleted;
  final CalendarEntry entry;

  /// A clock time, as in days.dart.
  final DateTime deletedAt;
}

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

  /// Who asks this person to share a calendar.
  List<ShareRequest> shareRequests = const [];

  /// Whether to offer the person a calendar for everyone at home.
  bool offersFamily = false;

  /// Home's own client at Google. Null when home can't import from there, and before
  /// the first answer.
  String? googleClientId;

  /// Where any name is a new video call. Null without one, and before the first answer.
  String? videoCallSite;

  /// True after a call failed because home can't be reached.
  bool cantReachHome = false;

  /// Null until the first answer. The device's own zone does until then.
  ZoneClock? _zoneClock;
  String? _timeZone;

  /// The clocks of the other zones in the settings, by their names.
  final _otherZoneClocks = <String, ZoneClock>{};

  final _kept = KeptMonths();
  late final _tasks = KeptTasks(api);
  late final _outbox = Outbox(api, cache);
  final _refusals = <String>[];
  final _newlyShared = <Calendar>[];

  /// The events whose guests should hear of a change, by their id.
  final _untold = <String, Untold>{};

  /// What [listPeople] found.
  List<Guest>? _people;

  /// What [_kept] has seen of the changes at home. Null until the first answer.
  String? _cursor;

  /// The days that a screen shows now.
  DateTime? _firstDay, _dayAfter;

  /// The last thing that [_callHome] was asked to do.
  Future<void> _lastCall = Future.value();

  late final LiveConnection? _live = _makeLiveConnection();
  Timer? _changeTimer;

  /// True while someone sees the app.
  bool _isListening = false;

  bool _isClosed = false;

  /// The time on the person's clock.
  DateTime get clockNow {
    final now = _now();
    final zoneClock = _zoneClock;
    if (zoneClock != null) return zoneClock.clockTimeAt(now);
    return now.toUtc().add(now.timeZoneOffset);
  }

  DateTime get today => dayOf(clockNow);

  /// How far the person's clock is ahead of UTC now. Null until home has said it.
  Duration? get zoneOffsetNow {
    // Read once: the clock goes on between two looks at it.
    final moment = now;
    return _zoneClock?.clockTimeAt(moment).difference(moment);
  }

  DateTime get now => _now().toUtc();

  /// The time on the person's clock at a UTC moment.
  DateTime clockTimeAt(DateTime moment) => _zoneClock?.clockTimeAt(moment) ?? moment;

  /// The day on the person's clock at a UTC moment.
  DateTime dayAt(DateTime moment) => dayOf(clockTimeAt(moment));

  /// Shows the phone's own copy, and then what is new at home. Without
  /// [listens] it doesn't wait for more, until [resume].
  Future<void> start({bool listens = true}) async {
    _isListening = listens;
    await _readCache();
    await refresh();
    if (_isListening && !_isClosed) {
      _live?.start(_cursor);
      unawaited(_loadMe());
    }
  }

  Future<void> _loadMe() => _callHome(() async {
    final me = await api.me();
    offersFamily = me.offersFamily;
    googleClientId = me.googleClientId;
    videoCallSite = me.videoCallSite;
  });

  /// Loads what changed at home. Also a new try after home could not be reached.
  Future<void> refresh() async {
    _tasks.expire();
    await _callHome(() async {
      // Asks first, because a change that went out can't be taken back any more.
      if (cantReachHome && waitingCount > 0) await _loadChanges();
      await _sendWaiting();
      await _loadChanges();
    });
    unawaited(loadTasks());
    unawaited(_loadMonthsAroundToday());
  }

  LiveConnection? _makeLiveConnection() {
    final openLive = api.openLive;
    if (openLive == null) return null;
    return LiveConnection(open: openLive, onOpen: _onLiveOpen, onChange: _onChangeAtHome);
  }

  void _onLiveOpen() {
    if (cantReachHome || waitingCount > 0) unawaited(refresh());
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
    if (_isListening && !_isClosed) {
      _live?.start(_cursor);
      unawaited(_loadMe());
    }
  }

  Future<void> _loadChanges() async {
    final changes = await api.sync(_cursor, _firstKeptMonth, _monthAfterKept);
    await _useSettings(changes.settings);
    _noteNewlyShared(changes.calendars);
    calendars = changes.calendars;
    shareRequests = changes.shareRequests;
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
    await _outbox.forgetDone();
    await _writeCache();
  }

  /// Remembers what someone else shared since the last time.
  void _noteNewlyShared(List<Calendar> newCalendars) {
    if (_cursor == null) return;
    for (final calendar in newCalendars) {
      final isNew = findCalendar(calendar.id) == null;
      if (isNew && calendar.role != Role.owner) _newlyShared.add(calendar);
    }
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
    if (_outbox.isEmpty) await _outbox.read();
    final state = await cache.readState();
    if (state == null || state.offsets.isEmpty) return;
    settings = state.settings;
    calendars = state.calendars;
    _timeZone = settings.timeZone;
    _zoneClock = ZoneClock(state.offsets);
    state.otherOffsets.forEach((zone, offsets) => _otherZoneClocks[zone] = ZoneClock(offsets));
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
      if (isFirstScreenThere) _notify();
    }
    _kept.takeChanged();
    _notify();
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
        otherOffsets: _otherZoneClocks.map((zone, clock) => MapEntry(zone, clock.offsets)),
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
    _notify();
    unawaited(_loadMonthsAroundToday());
  }

  Future<void> _useSettings(Settings newSettings) async {
    if (newSettings.timeZone != _timeZone) {
      final timeZone = newSettings.timeZone;
      _zoneClock = await _loadZoneClock(timeZone);
      _timeZone = timeZone;
      // The service lists days in the person's zone, so they moved.
      _kept.removeWhere((_) => true);
    }
    final otherZones = {
      ?newSettings.secondaryTimeZone,
      ?newSettings.thirdTimeZone,
      ...newSettings.worldClock,
    };
    for (final zone in otherZones) {
      _otherZoneClocks[zone] ??= await _loadZoneClock(zone);
    }
    _otherZoneClocks.removeWhere((zone, _) => !otherZones.contains(zone));
    settings = newSettings;
  }

  Future<ZoneClock> _loadZoneClock(String zone) async =>
      ZoneClock(await api.zoneOffsets(zone, _yearsFromNow(-5), _yearsFromNow(14)));

  /// The second and third zone, each with how far its clocks are ahead on [day].
  /// Without the ones that the person didn't pick or that are not loaded yet.
  List<(String, Duration)> otherHoursOn(DateTime day) {
    final zoneClock = _zoneClock;
    final noon = day.add(const Duration(hours: 12));
    final otherHours = <(String, Duration)>[];
    for (final zone in [?settings.secondaryTimeZone, ?settings.thirdTimeZone]) {
      final otherZoneClock = _otherZoneClocks[zone];
      if (zoneClock == null || otherZoneClock == null) continue;
      final isAheadBy = otherZoneClock.clockTimeAt(noon).difference(zoneClock.clockTimeAt(noon));
      otherHours.add((zone, isAheadBy));
    }
    return otherHours;
  }

  /// What the clocks show now in [zone], which is one of the zones in the settings.
  /// Null until its offsets are loaded.
  DateTime? clockNowIn(String zone) => _otherZoneClocks[zone]?.clockTimeAt(_now());

  DateTime _yearsFromNow(int years) => DateTime.utc(_now().year + years);

  /// Shows the days from [firstDay] until before [dayAfter], and loads what is
  /// missing.
  Future<void> show(DateTime firstDay, DateTime dayAfter) async {
    _firstDay = firstDay;
    _dayAfter = dayAfter;
    // The first try failed, so the settings and calendars are missing too.
    if (cantReachHome && _cursor == null) return start(listens: _isListening);
    unawaited(loadTasks());
    if (_listMissing(firstDay, dayAfter).isEmpty) return;
    return _callHome(_loadShownDays);
  }

  /// Loads these days too, and goes on showing the ones from before.
  Future<void> showAlso(DateTime firstDay, DateTime dayAfter) {
    final shownFirst = _firstDay ?? firstDay;
    final shownAfter = _dayAfter ?? dayAfter;
    return show(
      firstDay.isBefore(shownFirst) ? firstDay : shownFirst,
      dayAfter.isAfter(shownAfter) ? dayAfter : shownAfter,
    );
  }

  /// Loads the tasks that are missing. Not one of the calls in [_callHome],
  /// because the events never wait for the tasks.
  Future<void> loadTasks() async {
    if (_isClosed) return;
    await _tasks.load(_listTaskMonths());
    _notify();
  }

  /// The months whose tasks someone can see.
  Set<DateTime> _listTaskMonths() {
    final months = <DateTime>{};
    final firstDay = _firstDay, dayAfter = _dayAfter;
    if (firstDay != null && dayAfter != null) months.addAll(listMonths(firstDay, dayAfter));
    // A phone's home screen has the coming days, also while the app is closed.
    final isOnPhone = cache != null;
    if (isOnPhone) months.addAll(listMonths(today, addDays(today, _taskDaysAhead)));
    return months;
  }

  /// Whether this home has Kevin Tasks.
  bool get hasTasks => _tasks.isOn;

  /// Where a browser opens Kevin Tasks. Null when home doesn't know it.
  String? get tasksWebsite => _tasks.website;

  /// Whether to offer new tasks. One that isn't drawn would seem to be lost.
  bool get canAddTasks => hasTasks && _tasks.canChange && settings.showTasks;

  /// Makes a task in Kevin Tasks. [time] is like "18:00", or null for none. This and the
  /// next ones throw when home can't be reached or refuses. Nothing is kept for later.
  Future<void> addTask(String title, DateTime day, String? time, {required String key}) =>
      _changeTasks(() async => _tasks.put(await api.addTask(title, day, time, key: key)));

  /// Moves [task] to another day or time. Returns what moves it back.
  Future<Future<void> Function()> moveTask(DayTask task, DateTime day, String? time) async {
    await _sendTaskMove(task.id, day, time);
    return () => _sendTaskMove(task.id, task.day, task.time);
  }

  Future<void> _sendTaskMove(String taskId, DateTime day, String? time) => _changeTasks(
    () async => _tasks.put(await api.moveTask(taskId, day, time, key: newEventId())),
  );

  /// Finishes [task]. Returns what opens it again.
  Future<Future<void> Function()> finishTask(DayTask task) async {
    late final String finishedId;
    await _changeTasks(() async {
      finishedId = await api.finishTask(task.id, task.day, key: newEventId());
      _tasks.remove(task.id);
    });
    return () => _changeTasks(() async {
      await api.reopenTask(finishedId, key: newEventId());
      _tasks.put(task);
    });
  }

  /// Makes a change, and asks home for the tasks again. A repeating task is on another
  /// day then, and one that can't be changed may be gone.
  Future<void> _changeTasks(Future<void> Function() change) async {
    try {
      await change();
    } finally {
      _notify();
      _tasks.expire();
      unawaited(loadTasks());
    }
  }

  Future<void> setShowsTasks(bool shows) => _callHome(() async {
    await _useSettings(await api.changeSettings({'show_tasks': shows}));
  });

  /// One event in full, as the person opened it from [instance]. All of a series when
  /// [isWhole], with the start of its first time.
  Future<Event> event(Instance instance, {bool isWhole = false}) async {
    final unsentEvent = _outbox.findUnsentNew(instance.eventId);
    final recurrenceId = isWhole ? null : instance.recurrenceId;
    var event = unsentEvent == null
        ? await _readEvent(instance.eventId)
        : Event.fromJson(unsentEvent.fields);
    // A changed occurrence is an event of its own, with its own times.
    final isOfSeries = instance.eventId == instance.seriesId;
    if (isOfSeries && recurrenceId != null) event = event.occurrence(recurrenceId);
    for (final change in _outbox.changes) {
      if (change.isAbout(instance)) event = change.applyToEvent(event, recurrenceId);
    }
    return event;
  }

  /// Reads an event from home, or away from home from the phone's own copy.
  Future<Event> _readEvent(String eventId) async {
    if (cantReachHome) {
      final keptEvent = await cache?.readEvent(eventId);
      if (keptEvent != null) return keptEvent;
    }
    try {
      final event = await api.event(eventId);
      await cache?.writeEvent(event);
      return event;
    } on NotHome {
      final keptEvent = await cache?.readEvent(eventId);
      if (keptEvent == null) rethrow;
      return keptEvent;
    }
  }

  /// Saves a new event. This and the other calls that change an event throw when
  /// home refuses. The screen that made the change says why.
  Future<Saved> createEvent(Event event) => _save(
    PendingChange(
      kind: PendingKind.create,
      eventId: event.id,
      fields: event.toJson(),
      shown: _draw(event).waiting(),
    ),
  );

  /// Changes [event], which the person opened from [instance]. [covers] says
  /// what else changes when it repeats.
  Future<Saved> changeEvent(
    Event event,
    Map<String, Object?> changes, {
    required Instance instance,
    RepeatScope covers = RepeatScope.one,
  }) async {
    return _save(await _makeChange(event, changes, instance, covers));
  }

  /// Changes all of a [birthday], which is its whole series. The person opened it from
  /// [instance].
  Future<Saved> changeBirthday(
    Event birthday,
    Map<String, Object?> changes, {
    required Instance instance,
  }) {
    final recurrenceId = instance.recurrenceId;
    // It doesn't repeat yet while it waits to be sent.
    final occurrence = recurrenceId == null ? birthday : birthday.occurrence(recurrenceId);
    return changeEvent(
      occurrence,
      changesForOccurrence(birthday, occurrence, changes),
      instance: instance,
      covers: RepeatScope.all,
    );
  }

  Future<PendingChange> _makeChange(
    Event event,
    Map<String, Object?> changes,
    Instance instance,
    RepeatScope covers,
  ) async {
    final scope = _scopeOf(instance, covers);
    // An occurrence that was changed by itself has a revision of its own.
    final isInSeries = scope != null && event.id != instance.seriesId;
    final target = isInSeries ? await _readEvent(instance.seriesId!) : event;
    final changedEvent = Event.fromJson({...event.toJson(), ...changes});
    final start = readDayOrClockTime(event.start);
    return PendingChange(
      kind: PendingKind.change,
      eventId: target.id,
      baseRevision: target.revision,
      fields: changes,
      scope: scope,
      shown: _draw(changedEvent, instance: instance, before: event).waiting(),
      shift: readDayOrClockTime(changedEvent.start).difference(start),
    );
  }

  /// What a move by [startBy] can cover, in the order to ask.
  Future<List<RepeatScope>> listScopesForMove(
    Instance instance, {
    required Duration startBy,
  }) async {
    if (instance.seriesId == null) return [RepeatScope.one];
    final series = await event(instance);
    // It was changed by itself before, and has its own times since.
    if (series.seriesId != null) return [RepeatScope.one];
    final draft = EventDraft.of(series, ownTimeZone: settings.timeZone);
    draft.moveStart(draft.start.add(startBy));
    return [
      RepeatScope.one,
      RepeatScope.following,
      if (draft.fitsWholeSeries(series)) RepeatScope.all,
    ];
  }

  /// Moves the start and the end of what [instance] shows, and what [covers]
  /// says when it repeats. Returns what moves it back.
  Future<Future<void> Function()> moveEvent(
    Instance instance, {
    required Duration startBy,
    required Duration endBy,
    RepeatScope covers = RepeatScope.one,
  }) async {
    final event = await this.event(instance);
    final draft = EventDraft.of(event, ownTimeZone: settings.timeZone);
    final newEnd = draft.end.add(endBy);
    draft
      ..moveStart(draft.start.add(startBy))
      ..end = newEnd;
    final fields = draft.changesFrom(event);
    // The rule moves along to another weekday, but not for one event.
    if (covers == RepeatScope.one) fields.remove('rrule');
    final change = await _makeChange(event, fields, instance, covers);
    await _save(change);
    return () async {
      final moved = _findMoved(change);
      if (moved == null) return;
      // "This and following" are a series of their own by now.
      final coversMoved = covers == RepeatScope.one ? covers : RepeatScope.all;
      await moveEvent(moved, startBy: -startBy, endBy: -endBy, covers: coversMoved);
    };
  }

  /// Where the event of [change] is now.
  Instance? _findMoved(PendingChange change) {
    final shown = change.shown!;
    final day = dayOf(shown.start);
    final nearby = _listInstances(addDays(day, -1), addDays(day, 2));
    // The new event comes first: another time of its series can start then too.
    for (final eventId in [change.saved?.id, shown.eventId]) {
      for (final instance in nearby) {
        if (instance.eventId == eventId && instance.start == shown.start) return instance;
      }
    }
    return null;
  }

  /// Deletes what [instance] shows, and what [covers] says when it repeats.
  /// Returns what brings it back.
  Future<Future<void> Function()> deleteEvent(
    Instance instance, {
    RepeatScope covers = RepeatScope.one,
  }) async {
    final scope = _scopeOf(instance, covers);
    final change = PendingChange(
      kind: PendingKind.delete,
      eventId: scope == null ? instance.eventId : instance.seriesId!,
      scope: scope,
    );
    // Home may have an event that went out, even when no answer came.
    final newEvent = _outbox.findUnsentNew(instance.eventId);
    final wasNeverSent = newEvent != null && !newEvent.wasSent;
    // Undoing "this and following" gives the series its old rule back.
    final needsOldRule = scope?.covers == RepeatScope.following;
    final series = needsOldRule ? await _readEvent(change.eventId) : null;
    final invitationId = instance.seriesId ?? instance.eventId;
    final guestCount = await _countGuestsOf(invitationId);
    final saved = await _save(change);
    if (guestCount > 0 && saved == Saved.atHome) {
      final isAllGone = instance.seriesId == null || scope?.covers == RepeatScope.all;
      _untold[invitationId] = Untold(invitationId, guestCount, isCancelled: isAllGone);
    }
    return () async {
      if (wasNeverSent) {
        await _outbox.add(newEvent);
      } else if (_outbox.canTakeBack(change)) {
        await _outbox.remove(change);
      } else {
        await _restore(change, series);
      }
      _notify();
      await refresh();
    };
  }

  /// Null when only the event itself changes: it doesn't repeat, or it is an
  /// occurrence that was changed by itself before.
  EventScope? _scopeOf(Instance instance, RepeatScope covers) {
    final seriesId = instance.seriesId;
    final isEventOfItsOwn = instance.eventId != seriesId;
    if (seriesId == null || (isEventOfItsOwn && covers == RepeatScope.one)) return null;
    return EventScope(covers, instance.recurrenceId!);
  }

  /// Brings back what [deletion] deleted at home. [series] is how a series was
  /// before it ended early.
  Future<void> _restore(PendingChange deletion, Event? series) async {
    final eventId = deletion.eventId, scope = deletion.scope;
    final endedEarly = series != null && scope!.recurrenceId != series.start;
    if (!endedEarly) {
      final recurrenceId = scope?.covers == RepeatScope.one ? scope!.recurrenceId : null;
      await api.restoreEvent(eventId, recurrenceId: recurrenceId, key: newEventId());
      return;
    }
    final endedSeries = await api.event(eventId);
    await api.changeEvent(
      eventId,
      endedSeries.revision,
      {'rrule': series.rrule},
      scope: EventScope(RepeatScope.all, series.start),
      key: newEventId(),
    );
  }

  /// Shows a change at once, and sends it. A phone away from home keeps it for
  /// later. Anywhere else that throws, and the change is gone.
  Future<Saved> _save(PendingChange change) async {
    final carrier = await _outbox.add(change);
    _notify();
    if (cache != null && cantReachHome) {
      unawaited(refresh());
      return Saved.onPhone;
    }
    // Nothing is left to send when a new event was deleted before home had it.
    if (carrier == null) return Saved.atHome;
    carrier.isWatched = true;
    await refresh();
    carrier.isWatched = false;
    // The question about a conflict waited for this screen.
    _notify();
    final refusal = carrier.refusal;
    if (refusal != null) throw CalendarRefused(refusal);
    if (carrier.conflict != null) return Saved.asksFirst;
    if (!_outbox.waiting.contains(carrier)) {
      _noteUntold(carrier);
      return Saved.atHome;
    }
    if (cache != null) return Saved.onPhone;
    await _outbox.remove(carrier);
    _notify();
    throw const NotHome();
  }

  /// Remembers the events of [change] whose guests don't know it yet.
  void _noteUntold(PendingChange change) {
    final saved = change.saved;
    if (saved == null || saved.guestsToTell == 0) return;
    // "This and following" became a series of its own, and the old one ends early.
    for (final eventId in {saved.invitationId, if (change.scope != null) change.eventId}) {
      _untold[eventId] = Untold(eventId, saved.guestsToTell);
    }
  }

  /// How many guests the person invited to an event. 0 when nobody can tell now.
  Future<int> _countGuestsOf(String eventId) async {
    if (_outbox.findUnsentNew(eventId) != null) return 0;
    try {
      final event = await _readEvent(eventId);
      return event.organizer?.isMe ?? false ? event.guests.length : 0;
    } on NotHome {
      return 0;
    }
  }

  /// The events that the person changed, and whose guests should hear about it.
  /// Each is given once.
  List<Untold> takeUntold() {
    final untold = _untold.values.toList();
    _untold.clear();
    return untold;
  }

  /// Tells the guests of an event how it is now.
  Future<void> tellGuests(String eventId) async {
    await api.sendInvitations(eventId);
    await refresh();
  }

  /// Answers an invitation, for all of a repeating one. Returns false
  /// when the organizer doesn't know it yet.
  Future<bool> answer(String invitationId, Answer answer, {String? note}) async {
    final isSent = await api.answerInvitation(invitationId, answer, note: note);
    await refresh();
    return isSent;
  }

  /// The coming invitations that the person didn't answer, each once.
  List<CalendarEntry> get openInvitations {
    final entries = <String, CalendarEntry>{};
    final invited = _listInstances(today, _monthAfterKept).where((it) => it.needsAnswer);
    for (final entry in _makeEntries(invited.toList())..sort(compareEntries)) {
      // In a calendar of someone else it is their invitation.
      final isMine = entry.calendar.role == Role.owner && entry.end.isAfter(clockNow);
      final invitationId = entry.instance.seriesId ?? entry.instance.eventId;
      if (isMine) entries.putIfAbsent(invitationId, () => entry);
    }
    return entries.values.toList();
  }

  /// Who the person may want to invite: the people at home, then their contacts.
  /// Empty away from home.
  Future<List<Guest>> listPeople() async {
    final people = _people;
    if (people != null) return people;
    try {
      final me = await api.me();
      final ownAddress = guestOf(me.user).address;
      final found = {for (final person in me.household) guestOf(person).address: guestOf(person)};
      for (final contact in await api.contacts()) {
        if (contact.address != ownAddress) found.putIfAbsent(contact.address, () => contact);
      }
      return _people = found.values.toList();
    } on NotHome {
      return const [];
    } on CalendarRefused {
      return const [];
    }
  }

  /// When the person and [guests] are busy, on the person's own clock. The person
  /// comes first.
  Future<List<BusyGuest>> listBusyGuests(
    List<Guest> guests,
    DateTime firstDay,
    DateTime dayAfter, {
    String? withoutEventId,
  }) async {
    final me = guestOf((await api.me()).user);
    final everyone = [Guest(address: me.address, name: 'You')];
    everyone.addAll(guests.where((guest) => guest.address != me.address));
    final answers = await api.busyTimes(
      [for (final guest in everyone) guest.address],
      firstDay,
      dayAfter,
      withoutEventId: withoutEventId,
    );
    final busyGuests = <BusyGuest>[];
    for (final (index, answer) in answers.indexed) {
      final times = [
        for (final time in answer.times) BusyTime(clockTimeAt(time.start), clockTimeAt(time.end)),
      ];
      busyGuests.add(BusyGuest(everyone[index], isKnown: answer.isKnown, times: times));
    }
    return busyGuests;
  }

  /// A clock time in another zone, as the person's own clock shows it then.
  Future<DateTime> toOwnClock(DateTime clockTime, String timeZone) async {
    if (timeZone == settings.timeZone) return clockTime;
    final day = dayOf(clockTime);
    final offsets = await api.zoneOffsets(timeZone, addDays(day, -2), addDays(day, 2));
    return clockTimeAt(ZoneClock(offsets).momentAt(clockTime));
  }

  /// The change that someone else's change stands in the way of. The person has
  /// to choose.
  PendingChange? get conflict {
    final conflict = _outbox.conflict;
    return conflict == null || conflict.isWatched ? null : conflict;
  }

  /// How many changes home doesn't have yet.
  int get waitingCount => _outbox.waiting.length;

  Future<void> keepMine(PendingChange change) async {
    await _outbox.keepMine(change);
    await refresh();
  }

  Future<void> keepTheirs(PendingChange change) async {
    await _outbox.remove(change);
    _notify();
    await refresh();
  }

  /// What home said about changes that were sent later and that it won't take.
  /// Each is given once.
  List<String> takeRefusals() {
    final refusals = [..._refusals];
    _refusals.clear();
    return refusals;
  }

  /// The calendars that someone shared while the app was open. Each is given once.
  List<Calendar> takeNewlyShared() {
    final newlyShared = [..._newlyShared];
    _newlyShared.clear();
    return newlyShared;
  }

  Future<void> _sendWaiting() async {
    for (final change in await _outbox.send()) {
      if (!change.isWatched) _refusals.add(change.refusal!);
    }
  }

  /// When [event] happens, for the screens until home says it. [instance] shows
  /// it as it was [before].
  Instance _draw(Event event, {Instance? instance, Event? before}) {
    final endZone = event.endTimeZone ?? event.timeZone;
    var start = readDayOrClockTime(event.start);
    var end = readDayOrClockTime(event.end);
    if (!event.allDay) {
      final isInOldZone = before != null && before.timeZone == event.timeZone;
      final isInOldEndZone = isInOldZone && before.endTimeZone == event.endTimeZone;
      start = _momentAt(
        start,
        event.timeZone,
        oldTime: isInOldZone ? before.start : null,
        oldMoment: instance?.start,
      );
      end = _momentAt(
        end,
        endZone,
        oldTime: isInOldEndZone ? before.end : null,
        oldMoment: instance?.end,
      );
    }
    return Instance(
      eventId: instance?.eventId ?? event.id,
      calendarId: event.calendarId,
      title: event.title,
      location: event.location,
      colour: event.colour,
      allDay: event.allDay,
      start: start,
      end: end,
      status: event.status,
      busy: event.busy,
      seriesId: instance?.seriesId,
      recurrenceId: instance?.recurrenceId,
      reminders: event.reminders,
      detailsHidden: event.detailsHidden,
      myAnswer: event.myAnswer,
      kind: event.kind,
    );
  }

  /// The moment of a clock time in [timeZone]. The app knows the offsets of the
  /// person's own zones only. For another one it goes by an old time in the same
  /// zone, or else takes the person's own.
  DateTime _momentAt(DateTime clockTime, String? timeZone, {String? oldTime, DateTime? oldMoment}) {
    final ownClock = _zoneClock;
    if (ownClock == null) return clockTime;
    if (timeZone == settings.timeZone) return ownClock.momentAt(clockTime);
    final otherClock = _otherZoneClocks[timeZone];
    if (otherClock != null) return otherClock.momentAt(clockTime);
    if (oldTime == null || oldMoment == null) return ownClock.momentAt(clockTime);
    return oldMoment.add(clockTime.difference(readDayOrClockTime(oldTime)));
  }

  /// Null when the person doesn't have it any more.
  Calendar? findCalendar(String calendarId) {
    for (final calendar in calendars) {
      if (calendar.id == calendarId) return calendar;
    }
    return null;
  }

  /// Where a new event goes unless the person picks another calendar.
  Calendar? get defaultCalendar {
    for (final calendar in changeableCalendars) {
      if (calendar.shown) return calendar;
    }
    return changeableCalendars.firstOrNull;
  }

  /// The calendars that the person made here, and the rest of their list.
  Iterable<Calendar> get ownCalendars => calendars.where((it) => it.isOwn);
  Iterable<Calendar> get otherCalendars => calendars.where((it) => !it.isOwn);

  /// The calendars that events can go into.
  Iterable<Calendar> get changeableCalendars => calendars.where((it) => it.canChangeEvents);

  Future<void> setShown(Calendar calendar, bool shown) => _callHome(() async {
    _replaceCalendar(await api.changeMyCalendar(calendar.id, {'shown': shown}));
  });

  void _replaceCalendar(Calendar changed) {
    calendars = [for (final it in calendars) it.id == changed.id ? changed : it];
  }

  /// Makes a calendar. This and the next ones throw when home can't be reached
  /// or refuses, so the screen that asked can say so.
  Future<Calendar> createCalendar(
    String name,
    String colour, {
    String description = '',
    String? timeZone,
  }) async {
    final calendar = await api.createCalendar({
      'name': name,
      'colour': colour,
      'description': description,
      'time_zone': ?timeZone,
    });
    await refresh();
    return calendar;
  }

  /// Makes a calendar that gets its events from somewhere else.
  Future<Calendar> subscribe(Map<String, Object?> fields) async {
    final calendar = await api.subscribe(fields);
    await refresh();
    return calendar;
  }

  /// Reads a subscription again now.
  Future<Calendar> refreshSubscription(Calendar calendar) async {
    final refreshed = await api.refreshSubscription(calendar.id);
    await refresh();
    return refreshed;
  }

  /// Makes a new secret address for a calendar and returns it.
  Future<String> makeSecretAddress(Calendar calendar) async {
    final address = await api.makeSecretAddress(calendar.id);
    await refresh();
    return address;
  }

  Future<void> removeSecretAddress(Calendar calendar) async {
    await api.removeSecretAddress(calendar.id);
    await refresh();
  }

  /// Changes a calendar for everyone who has it, by the API's names.
  Future<void> changeCalendar(Calendar calendar, Map<String, Object?> changes) async {
    _replaceCalendar(await api.changeCalendar(calendar.id, changes));
    _notify();
  }

  /// Changes how a calendar looks and reminds in the person's own list.
  Future<void> changeMyCalendar(Calendar calendar, Map<String, Object?> changes) async {
    _replaceCalendar(await api.changeMyCalendar(calendar.id, changes));
    _notify();
  }

  /// Gives someone at home a role in a calendar, or takes them off it when [role]
  /// is null.
  Future<Shares> share(Calendar calendar, Person person, Role? role) async {
    final shares = await api.changeShare(calendar.id, person.id, role);
    await refresh();
    return shares;
  }

  /// Takes someone else's calendar out of the person's list.
  Future<void> leaveCalendar(Calendar calendar) async {
    final me = await api.me();
    await api.changeShare(calendar.id, me.user.id, null);
    await refresh();
  }

  Future<void> declineShareRequest(ShareRequest request) async {
    await api.declineShareRequest(request.id);
    await refresh();
  }

  /// Makes the calendar of [offersFamily].
  Future<void> createFamilyCalendar(String colour) async {
    await api.createCalendar({'name': 'Family', 'colour': colour, 'for_household': true});
    offersFamily = false;
    await refresh();
  }

  Future<void> declineFamilyCalendar() async {
    await api.changeSettings({'declined_family': true});
    offersFamily = false;
    _notify();
  }

  Future<void> deleteCalendar(Calendar calendar) async {
    await api.deleteCalendar(calendar.id);
    calendars = [
      for (final it in calendars)
        if (it.id != calendar.id) it,
    ];
    _notify();
    await refresh();
  }

  /// What happens from [firstDay] until before [dayAfter], in calendars that
  /// are ticked. The earliest is first, and the longest of those.
  List<CalendarEntry> entriesBetween(DateTime firstDay, DateTime dayAfter) {
    final calendarsById = {for (final calendar in calendars) calendar.id: calendar};
    final entries = <CalendarEntry>[];
    for (final instance in _listInstances(firstDay, dayAfter)) {
      final calendar = calendarsById[instance.calendarId];
      if (calendar == null || !calendar.shown) continue;
      final isDeclined = instance.myAnswer == Answer.declined;
      if (isDeclined && !settings.showDeclinedEvents) continue;
      final entry = _makeEntry(instance, calendar);
      if (entry.isBetween(firstDay, dayAfter)) entries.add(entry);
    }
    if (settings.showTasks) {
      entries.addAll(_tasks.between(firstDay, dayAfter).map(_makeTaskEntry));
    }
    entries.sort(compareEntries);
    return entries;
  }

  /// Finds events by their words. Away from home it searches the titles and
  /// places that the app has.
  Future<FoundEntries> search(
    String words, {
    String? calendarId,
    DateTime? firstDay,
    DateTime? dayAfter,
  }) async {
    SearchResults results;
    var isFromHome = true;
    try {
      results = await api.search(
        words,
        calendarId: calendarId,
        firstDay: firstDay,
        dayAfter: dayAfter,
      );
    } on NotHome {
      isFromHome = false;
      results = searchInstances(
        _listInstances(_firstKeptMonth, _monthAfterKept),
        words,
        now: now,
        today: today,
        calendarId: calendarId,
        firstDay: firstDay,
        dayAfter: dayAfter,
      );
    }
    return FoundEntries(
      upcoming: _makeEntries(results.upcoming),
      earlier: _makeEntries(results.earlier),
      isFromHome: isFromHome,
    );
  }

  /// Titles from past events that fit what the person has [typed], out of the
  /// months that the app has. Holidays and other people's calendars have none.
  List<String> suggestTitlesFor(String typed) {
    final calendarIds = {for (final calendar in changeableCalendars) calendar.id};
    final pastInstances = <Instance>[];
    for (final instance in _listInstances(_firstKeptMonth, addDays(today, 1))) {
      final isPast = instance.start.isBefore(now);
      final isOwn = calendarIds.contains(instance.calendarId) && !instance.detailsHidden;
      if (isPast && isOwn) pastInstances.add(instance);
    }
    return suggestTitles(pastInstances, typed);
  }

  /// What was deleted in the last 30 days, the last first.
  Future<List<TrashEntry>> listTrash() async {
    final entries = <TrashEntry>[];
    for (final deleted in await api.trash()) {
      final calendar = findCalendar(deleted.instance.calendarId);
      if (calendar == null) continue;
      entries.add(
        TrashEntry(
          deleted: deleted,
          entry: _makeEntry(deleted.instance, calendar),
          deletedAt: _zoneClock?.clockTimeAt(deleted.deletedAt) ?? deleted.deletedAt,
        ),
      );
    }
    return entries;
  }

  /// Brings something back. Its guests may have to hear that it isn't cancelled.
  Future<void> restoreFromTrash(TrashEntry entry) async {
    final deleted = entry.deleted;
    final restored = await api.restoreEvent(
      deleted.instance.eventId,
      recurrenceId: deleted.recurrenceId,
      key: newEventId(),
    );
    if (restored.guestsToTell > 0) {
      _untold[restored.invitationId] = Untold(restored.invitationId, restored.guestsToTell);
    }
    await refresh();
  }

  /// Removes one thing from the trash for good.
  Future<void> removeFromTrash(TrashEntry entry) =>
      api.removeFromTrash(entry.deleted.instance.eventId, recurrenceId: entry.deleted.recurrenceId);

  Future<void> emptyTrash() => api.emptyTrash();

  /// Lets Kevin read an event in a sentence. Nothing is saved.
  Future<KevinDraft> quickAdd(String sentence) => api.quickAdd(sentence, settings.timeZone);

  /// Asks Kevin a question. Returns what he says, and the events he used.
  Future<(String, List<CalendarEntry>)> askKevin(String question) async {
    final answer = await api.askKevin(question, settings.timeZone);
    return (answer.answer, _makeEntries(answer.sources));
  }

  List<CalendarEntry> _makeEntries(List<Instance> instances) {
    final entries = <CalendarEntry>[];
    for (final instance in instances) {
      final calendar = findCalendar(instance.calendarId);
      if (calendar != null) entries.add(_makeEntry(instance, calendar));
    }
    return entries;
  }

  /// The reminders that come after [from] and until [until], the first one
  /// first. A calendar that isn't ticked still reminds. Null until anything is
  /// loaded.
  List<Reminder>? remindersBetween(DateTime from, DateTime until) {
    final zoneClock = _zoneClock;
    if (zoneClock == null) return null;
    final reminders = <Reminder>[];
    final firstDay = addDays(dayAt(from), -1);
    final dayAfter = addDays(dayAt(until.add(longestReminder)), 2);
    for (final instance in _listInstances(firstDay, dayAfter)) {
      final calendar = findCalendar(instance.calendarId);
      if (calendar == null || instance.isOff) continue;
      for (final reminder in remindersOf(_makeEntry(instance, calendar), zoneClock)) {
        if (reminder.at.isAfter(from) && !reminder.at.isAfter(until)) reminders.add(reminder);
      }
    }
    reminders.sort((first, second) => first.at.compareTo(second.at));
    return reminders;
  }

  /// The event that starts at [start], if the app knows it. [eventId] can also name
  /// a series. A link from Kevin has the midnight of a whole day, which is not
  /// what the app keeps, so otherwise this is the one that starts on that day.
  CalendarEntry? findEntry(String eventId, DateTime start) {
    final day = dayAt(start);
    CalendarEntry? entryOnDay;
    for (final instance in _listInstances(addDays(day, -1), addDays(day, 2))) {
      final calendar = findCalendar(instance.calendarId);
      final isIt = instance.eventId == eventId || instance.seriesId == eventId;
      if (!isIt || calendar == null) continue;
      final entry = _makeEntry(instance, calendar);
      if (instance.start.isAtSameMomentAs(start)) return entry;
      if (entry.startsOn(day)) entryOnDay ??= entry;
    }
    return entryOnDay;
  }

  /// What home said, with the changes that it doesn't have yet.
  Iterable<Instance> _listInstances(DateTime firstDay, DateTime dayAfter) {
    if (_outbox.isEmpty) return _kept.between(firstDay, dayAfter);
    // A change can move an event into these days from the month beside them.
    var instances = _kept.between(addMonths(firstDay, -1), addMonths(dayAfter, 2)).toList();
    for (final change in _outbox.changes) {
      instances = change.applyTo(instances);
    }
    return instances;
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

  /// A task's day and time are the person's own already.
  CalendarEntry _makeTaskEntry(DayTask task) {
    final time = task.time;
    final dayAfter = addDays(task.day, 1);
    var start = task.day;
    var end = dayAfter;
    if (time != null) {
      start = readDayOrClockTime('${writeDay(task.day)}T$time');
      end = start.add(_taskLength);
      // Late in the evening it would go on into the next day.
      if (end.isAfter(dayAfter)) end = dayAfter;
    }
    return CalendarEntry(
      instance: Instance(
        eventId: 'task-${task.id}',
        calendarId: _tasksCalendar.id,
        title: task.title,
        allDay: time == null,
        start: start,
        end: end,
      ),
      calendar: _tasksCalendar,
      start: start,
      end: end,
      task: task,
      canMoveTask: _tasks.canChange,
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
    _notify();
  }

  void _notify() {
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
