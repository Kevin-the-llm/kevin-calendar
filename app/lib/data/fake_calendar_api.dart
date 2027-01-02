// A made-up household in memory, for the demo and the tests. Nothing is sent
// or kept.
import 'app_password.dart';
import 'calendar_api.dart';
import 'calendar_file.dart';
import 'days.dart';
import 'demo_events.dart';
import 'demo_kevin.dart';
import 'demo_files.dart';
import 'demo_guests.dart';
import 'demo_google.dart';
import 'demo_series.dart';
import 'demo_shares.dart';
import 'demo_subscriptions.dart';
import 'demo_tasks.dart';
import 'event_draft.dart';
import 'google_calendar.dart';
import 'home_http.dart';
import 'live_connection.dart';
import 'debug_report.dart';
import 'kevin.dart';
import 'models.dart';
import 'word_search.dart';

class FakeCalendarApi implements CalendarApi {
  FakeCalendarApi({DateTime Function()? now, this.hasTasks = false}) : _now = now ?? DateTime.now {
    final localNow = _now().toLocal();
    for (final event in demoEventsAround(
      DateTime.utc(localNow.year, localNow.month, localNow.day),
    )) {
      _events[event.id] = event;
    }
  }

  final DateTime Function() _now;

  /// Whether this home has Kevin Tasks.
  final bool hasTasks;

  Settings _settings = const Settings(timeZone: demoTimeZone);
  final _calendars = {for (final calendar in demoCalendars) calendar.id: calendar};
  final _events = <String, Event>{};
  final _deletedEvents = <String, Event>{};
  late final _tasks = demoTasksAround(dayOf(_now().toLocal()));
  final _finishedTasks = <DayTask>[];

  /// The last deleted first.
  final _trash = <DeletedEvent>[];

  late final _series = DemoSeries(_events);

  /// The tests turn this on to see what the app does away from home.
  bool isAway = false;

  void _checkHome() {
    if (isAway) throw const NotHome();
  }

  final _shares = DemoShares();

  /// The files at events, by id.
  final _files = <String, CalendarFile>{};

  /// Where each calendar of the demo's Google went.
  final _googleTargets = <String, String>{};

  /// The tests set these to see what the app asks the person.
  bool offersFamily = false;
  String? googleClientId = 'demo';
  String? videoCallSite = 'https://meet.example.com/';
  List<ShareRequest> shareRequests = const [];

  @override
  Future<Me> me() async {
    _checkHome();
    return Me(
      user: demoMe,
      household: demoHousehold,
      offersFamily: offersFamily,
      googleClientId: googleClientId,
      videoCallSite: videoCallSite,
    );
  }

  @override
  Future<Connection> connection() async =>
      const Connection(tlsGroup: 'X25519MLKEM768', postQuantum: true, viaVpn: false);

  @override
  Future<Settings> changeSettings(Map<String, Object?> changes) async {
    _checkHome();
    _settings = Settings.fromJson({..._settings.toJson(), ...changes});
    return _settings;
  }

  @override
  Future<Changes> sync(String? cursor, DateTime firstDay, DateTime dayAfter) async {
    _checkHome();
    // Without a log of what changed, everything is loaded again.
    return Changes(
      cursor: '0',
      reset: true,
      settings: _settings,
      calendars: _calendars.values.toList(),
      shareRequests: shareRequests,
    );
  }

  @override
  OpenLive? get openLive => null;

  @override
  Future<Calendar> createCalendar(Map<String, Object?> fields) async {
    _checkHome();
    final calendar = Calendar(
      id: 'c_${newEventId()}',
      name: fields['name']! as String,
      colour: fields['colour']! as String,
      timeZone: _settings.timeZone,
      position: _calendars.length,
      reminders: const [30],
    );
    if (fields['for_household'] == true) _shares.change(calendar.id, everyoneId, Role.write);
    return _calendars[calendar.id] = calendar;
  }

  @override
  Future<Shares> shares(String calendarId) async {
    _checkHome();
    return _shares.of(calendarId);
  }

  @override
  Future<Shares> changeShare(String calendarId, String personId, Role? role) async {
    _checkHome();
    if (personId == demoMe.id && _calendars[calendarId]!.role != Role.owner) {
      _calendars.remove(calendarId);
      return const Shares([]);
    }
    shareRequests = [
      for (final request in shareRequests)
        if (request.person.id != personId) request,
    ];
    return _shares.change(calendarId, personId, role);
  }

  /// Nobody is there to answer.
  @override
  Future<void> askToShare(String personId) async => _checkHome();

  @override
  Future<void> declineShareRequest(String requestId) async {
    _checkHome();
    shareRequests = [
      for (final request in shareRequests)
        if (request.id != requestId) request,
    ];
  }

  @override
  Future<List<FoundCalendar>> lookInside(CalendarFile file) async {
    _checkHome();
    final demoFile = DemoFile.read(file, _settings.timeZone);
    return [FoundCalendar(name: demoFile.name, eventCount: demoFile.events.length)];
  }

  @override
  Future<String> googleAccessToken(String code) async => 'demo';

  @override
  Future<List<GoogleCalendar>> googleCalendars(String accessToken) async {
    _checkHome();
    return [
      for (final googleCalendar in demoGoogleCalendars)
        GoogleCalendar(
          googleCalendarId: googleCalendar.googleCalendarId,
          name: googleCalendar.name,
          colour: googleCalendar.colour,
          calendarId: _googleTargets[googleCalendar.googleCalendarId],
        ),
    ];
  }

  @override
  Future<GoogleImportStep> importGoogleCalendar(
    String accessToken,
    String googleCalendarId,
    String calendarId, {
    String? startAtEvent,
  }) async {
    _checkHome();
    final isFirstTime = !_googleTargets.containsKey(googleCalendarId);
    _googleTargets[googleCalendarId] = calendarId;
    if (!isFirstTime) return const GoogleImportStep(ImportReport(done: 1, total: 1, unchanged: 1));
    final event = makeDemoGoogleEvent(googleCalendarId, calendarId, _now());
    _events[event.id] = event;
    return const GoogleImportStep(ImportReport(done: 1, total: 1, added: 1));
  }

  @override
  Future<ImportReport> importFile(
    CalendarFile file,
    Map<int, String> calendarIds, {
    required int startAt,
  }) async {
    _checkHome();
    final events = DemoFile.read(file, _settings.timeZone).events;
    for (final event in events) {
      _events[event.id] = Event.fromJson({...event.toJson(), 'calendar_id': calendarIds[0]});
    }
    return ImportReport(done: events.length, total: events.length, added: events.length);
  }

  @override
  Future<CalendarFile> exportCalendar(Calendar calendar) async {
    _checkHome();
    return writeDemoFile(
      calendar,
      _events.values.where((event) => event.calendarId == calendar.id),
    );
  }

  @override
  Future<CalendarFile> exportAll() async =>
      throw const CalendarRefused('The demo can only export one calendar at a time.');

  @override
  Future<Attachment> uploadFile(CalendarFile file) async {
    _checkHome();
    final id = 'f_${newEventId()}';
    _files[id] = file;
    return Attachment(id: id, name: file.name, size: file.bytes.length);
  }

  @override
  Future<CalendarFile> downloadFile(Attachment attachment) async {
    _checkHome();
    return _files[attachment.id]!;
  }

  @override
  Future<Calendar> changeCalendar(String calendarId, Map<String, Object?> changes) {
    final refreshHours = changes['refresh_hours'];
    if (refreshHours == null) return changeMyCalendar(calendarId, changes);
    final subscription = _calendars[calendarId]!.subscription!.toJson();
    return changeMyCalendar(calendarId, {
      'subscription': {...subscription, 'refresh_hours': refreshHours},
    });
  }

  /// Reads nothing: the demo makes up what is in the calendar.
  @override
  Future<Calendar> subscribe(Map<String, Object?> fields) async {
    _checkHome();
    final demoSubscription = DemoSubscription.read(fields);
    final calendar = Calendar(
      id: 'c_${newEventId()}',
      name: fields['name'] as String? ?? demoSubscription.name,
      colour: fields['colour']! as String,
      timeZone: _settings.timeZone,
      kind: 'subscription',
      position: _calendars.length,
      subscription: Subscription(
        source: demoSubscription.source,
        refreshHours: 24,
        refreshedAt: _now().toUtc(),
      ),
    );
    for (final event in demoSubscription.makeEvents(calendar.id, _now().toLocal())) {
      _events[event.id] = event;
    }
    return _calendars[calendar.id] = calendar;
  }

  @override
  Future<Calendar> refreshSubscription(String calendarId) async {
    _checkHome();
    final subscription = _calendars[calendarId]!.subscription!.toJson();
    return changeMyCalendar(calendarId, {
      'subscription': {...subscription, 'problem': null},
    });
  }

  @override
  Future<List<HolidayCountry>> holidayCountries() async {
    _checkHome();
    return demoHolidayCountries;
  }

  @override
  Future<String> makeSecretAddress(String calendarId) async {
    await changeMyCalendar(calendarId, {'has_secret_address': true});
    return 'https://calendar.example.com/feeds/${newEventId()}.ics';
  }

  @override
  Future<void> removeSecretAddress(String calendarId) =>
      changeMyCalendar(calendarId, {'has_secret_address': false});

  final _appPasswords = <AppPassword>[];

  @override
  String get otherAppsAddress => 'https://calendar.example.com/dav/';

  @override
  Future<List<AppPassword>> appPasswords() async {
    _checkHome();
    return [..._appPasswords];
  }

  @override
  Future<NewAppPassword> makeAppPassword(String name) async {
    _checkHome();
    final appPassword = AppPassword(id: newEventId(), name: name);
    _appPasswords.add(appPassword);
    return NewAppPassword(appPassword: appPassword, password: 'demo-only-opens-nothing');
  }

  @override
  Future<void> removeAppPassword(String passwordId) async {
    _checkHome();
    _appPasswords.removeWhere((appPassword) => appPassword.id == passwordId);
  }

  @override
  Future<void> deleteCalendar(String calendarId) async {
    _checkHome();
    if (_calendars.length == 1) {
      throw const CalendarRefused('You need at least one calendar. Make another one first.');
    }
    _calendars.remove(calendarId);
    _events.removeWhere((_, event) => event.calendarId == calendarId);
  }

  @override
  Future<Calendar> changeMyCalendar(String calendarId, Map<String, Object?> changes) async {
    _checkHome();
    final calendar = Calendar.fromJson({..._calendars[calendarId]!.toJson(), ...changes});
    _calendars[calendarId] = calendar;
    return calendar;
  }

  @override
  Future<List<Instance>> instances(DateTime firstDay, DateTime dayAfter) async {
    _checkHome();
    final instances = <Instance>[];
    for (final (event, seriesId) in _listOccurrences(dayAfter)) {
      final instance = _instanceOf(event, seriesId);
      // A day more on both sides, because the days are in the person's zone.
      final startsTooLate = instance.start.isAfter(addDays(dayAfter, 1));
      final endsTooEarly = instance.end.isBefore(addDays(firstDay, -1));
      if (!startsTooLate && !endsTooEarly) instances.add(instance);
    }
    return instances;
  }

  @override
  Future<DayTasks> tasks(DateTime firstDay, DateTime dayAfter) async {
    _checkHome();
    if (!hasTasks) return const DayTasks(isOn: false);
    final tasks = <DayTask>[];
    for (final task in _tasks) {
      final isInDays = !task.day.isBefore(firstDay) && task.day.isBefore(dayAfter);
      if (isInDays) tasks.add(task);
    }
    return DayTasks(isOn: true, canChange: true, tasks: tasks);
  }

  @override
  Future<DayTask> addTask(String title, DateTime day, String? time, {required String key}) async {
    _checkHome();
    final task = DayTask(id: newEventId(), title: title, day: day, time: time);
    _tasks.add(task);
    return task;
  }

  @override
  Future<DayTask> moveTask(String taskId, DateTime day, String? time, {required String key}) async {
    final task = _takeTask(taskId, _tasks);
    final moved = DayTask(id: taskId, title: task.title, day: day, time: time);
    _tasks.add(moved);
    return moved;
  }

  @override
  Future<String> finishTask(String taskId, DateTime day, {required String key}) async {
    _finishedTasks.add(_takeTask(taskId, _tasks));
    return taskId;
  }

  @override
  Future<void> reopenTask(String finishedId, {required String key}) async =>
      _tasks.add(_takeTask(finishedId, _finishedTasks));

  /// Takes a task out of [tasks], and returns it.
  DayTask _takeTask(String taskId, List<DayTask> tasks) {
    _checkHome();
    final index = tasks.indexWhere((task) => task.id == taskId);
    if (index == -1) throw const CalendarRefused("This task isn't there any more.");
    return tasks.removeAt(index);
  }

  @override
  Future<SearchResults> search(
    String words, {
    String? calendarId,
    DateTime? firstDay,
    DateTime? dayAfter,
  }) async {
    final now = _now().toUtc();
    return searchInstances(
      await instances(addMonths(now, -12), addMonths(now, 12)),
      words,
      now: now,
      today: dayOf(now),
      calendarId: calendarId,
      firstDay: firstDay,
      dayAfter: dayAfter,
    );
  }

  /// Every event until [lastDay], and a repeating one once for each time it
  /// happens. With the id of its series.
  List<(Event, String?)> _listOccurrences(DateTime lastDay) {
    final occurrences = <(Event, String?)>[];
    for (final event in _events.values) {
      if (event.rrule == null) {
        final isShown = event.seriesId == null || _series.isStillPartOfSeries(event);
        if (isShown) occurrences.add((event, event.seriesId));
        continue;
      }
      for (final occurrence in _series.occurrencesOf(event, lastDay)) {
        occurrences.add((occurrence, event.id));
      }
    }
    return occurrences;
  }

  /// [isWhole] is for a series in the trash, which is not one of its occurrences.
  Instance _instanceOf(Event event, String? seriesId, {bool isWhole = false}) => Instance(
    eventId: event.id,
    calendarId: event.calendarId,
    title: event.title,
    location: event.location,
    colour: event.colour,
    allDay: event.allDay,
    start: _toMoment(event.start, event.timeZone),
    end: _toMoment(event.end, event.endTimeZone ?? event.timeZone),
    status: event.status,
    busy: event.busy,
    seriesId: seriesId,
    recurrenceId: event.rrule == null || isWhole ? event.recurrenceId : event.start,
    reminders: event.reminders,
    detailsHidden: event.detailsHidden,
    myAnswer: event.myAnswer,
    kind: event.kind,
  );

  DateTime _toMoment(String clockTime, String? timeZone) {
    final typed = readDayOrClockTime(clockTime);
    if (timeZone == null) return typed;
    return typed.subtract(Duration(minutes: _offsetOf(timeZone)));
  }

  @override
  Future<Event> event(String eventId) async {
    _checkHome();
    return _events[eventId]!;
  }

  @override
  Future<Event> createEvent(Event event, {required String key}) async {
    _checkHome();
    return _events[event.id] = noteDemoGuests(event);
  }

  @override
  Future<Event> changeEvent(
    String eventId,
    int baseRevision,
    Map<String, Object?> changes, {
    EventScope? scope,
    required String key,
  }) async {
    _checkHome();
    final event = _events[eventId]!;
    if (scope != null) {
      final changed = noteDemoGuests(_series.change(event, scope, changes));
      return _events[changed.id] = changed;
    }
    final nextRevision = {'revision': event.revision + 1};
    final changed = Event.fromJson({...event.toJson(), ...changes, ...nextRevision});
    return _events[eventId] = noteDemoGuests(changed);
  }

  @override
  Future<int> sendInvitations(String eventId) async {
    _checkHome();
    final event = _events[eventId];
    if (event != null) _events[eventId] = tellDemoGuests(event);
    return 0;
  }

  @override
  Future<bool> answerInvitation(String eventId, Answer answer, {String? note}) async {
    _checkHome();
    _events[eventId] = answerDemoInvitation(_events[eventId]!, answer);
    return true;
  }

  @override
  Future<List<Guest>> contacts() async {
    _checkHome();
    return demoContacts;
  }

  @override
  Future<List<BusyPerson>> busyTimes(
    List<String> addresses,
    DateTime firstDay,
    DateTime dayAfter, {
    String? withoutEventId,
  }) async {
    _checkHome();
    final offset = Duration(minutes: _offsetOf(_settings.timeZone));
    final ownAddress = guestOf(demoMe).address;
    final ownTimes = [
      for (final instance in await instances(firstDay, dayAfter))
        if (instance.busy && (instance.seriesId ?? instance.eventId) != withoutEventId)
          BusyTime(instance.start, instance.end),
    ];
    final homeAddresses = [for (final person in demoHousehold) guestOf(person).address];
    final people = <BusyPerson>[];
    for (final address in addresses) {
      final isAtHome = homeAddresses.contains(address);
      var times = const <BusyTime>[];
      if (address == ownAddress) times = ownTimes;
      if (isAtHome) times = listDemoBusyTimes(address, firstDay, dayAfter, offset);
      final isKnown = isAtHome || address == ownAddress;
      people.add(BusyPerson(address: address, isKnown: isKnown, times: times));
    }
    return people;
  }

  @override
  Future<void> deleteEvent(String eventId, {EventScope? scope, required String key}) async {
    _checkHome();
    if (scope != null && scope.covers != RepeatScope.all) {
      final series = _events[eventId]!;
      _series.delete(series, scope);
      if (scope.covers == RepeatScope.one) {
        _putInTrash(_instanceOf(series.occurrence(scope.recurrenceId), eventId));
      }
      return;
    }
    final event = _events.remove(eventId);
    if (event == null) return;
    _deletedEvents[eventId] = event;
    _putInTrash(_instanceOf(event, event.rrule == null ? event.seriesId : eventId, isWhole: true));
  }

  @override
  Future<Event> restoreEvent(String eventId, {String? recurrenceId, required String key}) async {
    _checkHome();
    _takeFromTrash(eventId, recurrenceId);
    if (recurrenceId != null) return _series.restore(_events[eventId]!, recurrenceId);
    // An Undo can have brought it back already.
    return _events[eventId] = _deletedEvents.remove(eventId) ?? _events[eventId]!;
  }

  void _putInTrash(Instance instance) =>
      _trash.insert(0, DeletedEvent(deletedAt: _now().toUtc(), instance: instance));

  void _takeFromTrash(String eventId, String? recurrenceId) =>
      _trash.removeWhere((it) => it.instance.eventId == eventId && it.recurrenceId == recurrenceId);

  @override
  Future<List<DeletedEvent>> trash() async {
    _checkHome();
    // One occurrence can't come back while its series is deleted too.
    return [
      for (final it in _trash)
        if (it.recurrenceId == null || _events.containsKey(it.instance.eventId)) it,
    ];
  }

  @override
  Future<void> removeFromTrash(String eventId, {String? recurrenceId}) async {
    _checkHome();
    _takeFromTrash(eventId, recurrenceId);
  }

  @override
  Future<void> emptyTrash() async {
    _checkHome();
    _trash.clear();
  }

  @override
  Future<DebugReport> sendDebugReport(NewDebugReport report) async => const DebugReport(
    id: 'dr_demo',
    analysis: 'This is the demo, so nothing was sent. The log shows no error.',
  );

  bool _kevinRemembers = false;

  @override
  Future<KevinMemory> kevinMemory() async {
    _checkHome();
    return KevinMemory(isAvailable: true, isOn: _kevinRemembers);
  }

  @override
  Future<KevinMemory> changeKevinMemory(bool isOn) {
    _kevinRemembers = isOn;
    return kevinMemory();
  }

  @override
  Future<KevinDraft> quickAdd(String sentence, String timeZone) async {
    _checkHome();
    return readDemoSentence(sentence, dayOf(_clockTimeOf(_now().toUtc())));
  }

  @override
  Future<KevinAnswer> askKevin(String question, String timeZone) async {
    final now = _clockTimeOf(_now().toUtc());
    final comingEvents = await instances(dayOf(now), addDays(dayOf(now), 14));
    final times = [
      for (final instance in comingEvents)
        (
          instance: instance,
          start: instance.allDay ? instance.start : _clockTimeOf(instance.start),
          end: instance.allDay ? instance.end : _clockTimeOf(instance.end),
        ),
    ]..sort((first, second) => first.start.compareTo(second.start));
    return answerInDemo(question, times, now);
  }

  DateTime _clockTimeOf(DateTime moment) =>
      moment.add(Duration(minutes: _offsetOf(_settings.timeZone)));

  @override
  Future<List<Zone>> zones(DateTime day) async {
    _checkHome();
    return [
      for (final name in [...demoOffsets.keys, demoTimeZone])
        Zone(name: name, offsetMinutes: _offsetOf(name)),
    ];
  }

  @override
  Future<List<ZoneOffset>> zoneOffsets(
    String timeZone,
    DateTime firstDay,
    DateTime dayAfter,
  ) async {
    _checkHome();
    return [ZoneOffset(from: firstDay, minutes: _offsetOf(timeZone))];
  }

  /// The demo's own zone runs like the device's clock, so that the line that
  /// shows the time is right.
  int _offsetOf(String timeZone) =>
      demoOffsets[timeZone] ?? _now().toLocal().timeZoneOffset.inMinutes;
}
