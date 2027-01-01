// The JSON of shared/api/openapi.yaml as Dart classes.
import 'days.dart';
import 'guests.dart';
import 'household.dart';

export 'guests.dart';
export 'household.dart';

/// How the app reaches home.
class Connection {
  const Connection({required this.tlsGroup, required this.postQuantum, required this.viaVpn});

  factory Connection.fromJson(Map<String, Object?> json) => Connection(
    tlsGroup: json['tls_group'] as String,
    postQuantum: json['post_quantum'] as bool,
    viaVpn: json['via'] == 'vpn',
  );

  final String tlsGroup;
  final bool postQuantum;
  final bool viaVpn;
}

/// The person's settings. The names in [toJson] are the API's.
class Settings {
  const Settings({
    this.timeZone = 'UTC',
    this.secondaryTimeZone,
    this.thirdTimeZone,
    this.worldClock = const [],
    this.weekStart = 'monday',
    this.timeFormat = '12h',
    this.defaultView = 'automatic',
    this.customViewDays = 4,
    this.eventLengthMinutes = 60,
    this.showWeekends = true,
    this.showWeekNumbers = false,
    this.showDeclinedEvents = true,
    this.dimPastEvents = false,
    this.kevin = true,
    this.showTasks = true,
    this.theme = 'system',
  });

  factory Settings.fromJson(Map<String, Object?> json) => Settings(
    timeZone: json['time_zone'] as String,
    secondaryTimeZone: json['secondary_time_zone'] as String?,
    thirdTimeZone: json['third_time_zone'] as String?,
    // A copy on the phone can be from before there was one.
    worldClock: (json['world_clock'] as List? ?? const []).cast<String>(),
    weekStart: json['week_start'] as String,
    timeFormat: json['time_format'] as String,
    defaultView: json['default_view'] as String,
    customViewDays: json['custom_view_days'] as int,
    eventLengthMinutes: json['event_length_minutes'] as int,
    showWeekends: json['show_weekends'] as bool,
    showWeekNumbers: json['show_week_numbers'] as bool,
    showDeclinedEvents: json['show_declined_events'] as bool,
    dimPastEvents: json['dim_past_events'] as bool,
    kevin: json['kevin'] as bool? ?? true,
    // A copy on the phone can be from before there were any tasks.
    showTasks: json['show_tasks'] as bool? ?? true,
    theme: json['theme'] as String,
  );

  final String timeZone;
  final String? secondaryTimeZone, thirdTimeZone;

  /// The zones whose time is shown beside the calendar.
  final List<String> worldClock;
  final String weekStart;
  final String timeFormat;
  final String defaultView;
  final int customViewDays;
  final int eventLengthMinutes;
  final bool showWeekends;
  final bool showWeekNumbers;
  final bool showDeclinedEvents;
  final bool dimPastEvents;

  /// Whether the app offers Kevin's help.
  final bool kevin;

  /// Whether the tasks from Kevin Tasks are drawn.
  final bool showTasks;
  final String theme;

  Map<String, Object?> toJson() => {
    'time_zone': timeZone,
    'secondary_time_zone': secondaryTimeZone,
    'third_time_zone': thirdTimeZone,
    'world_clock': worldClock,
    'week_start': weekStart,
    'time_format': timeFormat,
    'default_view': defaultView,
    'custom_view_days': customViewDays,
    'event_length_minutes': eventLengthMinutes,
    'show_weekends': showWeekends,
    'show_week_numbers': showWeekNumbers,
    'show_declined_events': showDeclinedEvents,
    'dim_past_events': dimPastEvents,
    'kevin': kevin,
    'show_tasks': showTasks,
    'theme': theme,
  };
}

/// Where the events of a calendar come from, when they are not made here.
class Subscription {
  const Subscription({
    required this.source,
    required this.refreshHours,
    this.refreshedAt,
    this.problem,
  });

  factory Subscription.fromJson(Map<String, Object?> json) {
    final refreshedAt = json['refreshed_at'] as String?;
    return Subscription(
      source: json['source'] as String,
      refreshHours: json['refresh_hours'] as int,
      refreshedAt: refreshedAt == null ? null : DateTime.parse(refreshedAt),
      problem: json['problem'] as String?,
    );
  }

  /// The host of its address, or the country of its holidays.
  final String source;

  /// Home reads it again after so many hours.
  final int refreshHours;

  /// A UTC moment. Null until all of it is in.
  final DateTime? refreshedAt;

  /// Why the last try didn't work, written for the person. Null when it did.
  final String? problem;

  Map<String, Object?> toJson() => {
    'source': source,
    'refresh_hours': refreshHours,
    'refreshed_at': refreshedAt == null ? null : writeMoment(refreshedAt!),
    'problem': problem,
  };
}

/// A country with public holidays that home knows.
class HolidayCountry {
  const HolidayCountry({
    required this.code,
    required this.name,
    this.languages = const [],
    this.regions = const [],
  });

  factory HolidayCountry.fromJson(Map<String, Object?> json) => HolidayCountry(
    code: json['code'] as String,
    name: json['name'] as String,
    languages: readList(json['languages'], CodeAndName.fromJson),
    regions: readList(json['regions'], CodeAndName.fromJson),
  );

  final String code;
  final String name;

  /// What the holidays can be written in, the country's own first. Empty when
  /// there is no choice.
  final List<CodeAndName> languages;

  /// The parts of the country that have holidays of their own.
  final List<CodeAndName> regions;
}

/// A code of the API, and its name for a person.
class CodeAndName {
  const CodeAndName(this.code, this.name);

  factory CodeAndName.fromJson(Map<String, Object?> json) =>
      CodeAndName(json['code'] as String, json['name'] as String);

  final String code;
  final String name;
}

/// A calendar as this person sees it.
class Calendar {
  const Calendar({
    required this.id,
    required this.name,
    required this.colour,
    this.description = '',
    this.timeZone = 'UTC',
    this.kind = 'own',
    this.role = Role.owner,
    this.owner = const Person(id: '', name: ''),
    this.shown = true,
    this.position = 0,
    this.reminders = const [],
    this.allDayReminders = const [],
    this.subscription,
    this.hasSecretAddress = false,
  });

  factory Calendar.fromJson(Map<String, Object?> json) => Calendar(
    id: json['id'] as String,
    name: json['name'] as String,
    description: json['description'] as String,
    timeZone: json['time_zone'] as String,
    kind: json['kind'] as String,
    role: Role.fromName(json['role']),
    owner: _readOwner(json['owner']),
    colour: json['colour'] as String,
    shown: json['shown'] as bool,
    position: json['position'] as int,
    reminders: _readMinutes(json['reminders']) ?? const [],
    allDayReminders: _readMinutes(json['reminders_all_day']) ?? const [],
    subscription: _readSubscription(json['subscription']),
    // A copy on the phone can be from before there were any.
    hasSecretAddress: json['has_secret_address'] as bool? ?? false,
  );

  static Subscription? _readSubscription(Object? json) =>
      json == null ? null : Subscription.fromJson(json as Map<String, Object?>);

  /// A copy on the phone from before calendars were shared has no owner.
  static Person _readOwner(Object? owner) => owner == null
      ? const Person(id: '', name: '')
      : Person.fromJson(owner as Map<String, Object?>);

  final String id;
  final String name;
  final String description;
  final String timeZone;
  final String kind;
  final Role role;
  final Person owner;

  /// One of the names in ui/event_colours.dart.
  final String colour;
  final bool shown;
  final int position;

  /// How many minutes before its events the person is reminded, unless an event
  /// says otherwise. An all-day event starts at midnight.
  final List<int> reminders, allDayReminders;

  /// Null for a calendar that people fill in here.
  final Subscription? subscription;

  /// Whether other apps can read it at a secret address.
  final bool hasSecretAddress;

  /// Whether the person can change its events.
  bool get canChangeEvents => subscription == null && role.canWrite;

  /// Whether the person made it here, and nobody else did.
  bool get isOwn => subscription == null && role == Role.owner;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'description': description,
    'time_zone': timeZone,
    'kind': kind,
    'role': role.name,
    'owner': owner.toJson(),
    'colour': colour,
    'shown': shown,
    'position': position,
    'reminders': reminders,
    'reminders_all_day': allDayReminders,
    'subscription': subscription?.toJson(),
    'has_secret_address': hasSecretAddress,
  };
}

/// A file at an event. Home keeps the file itself.
class Attachment {
  const Attachment({required this.id, required this.name, required this.size});

  factory Attachment.fromJson(Map<String, Object?> json) =>
      Attachment(id: json['id'] as String, name: json['name'] as String, size: json['size'] as int);

  final String id;
  final String name;

  /// In bytes.
  final int size;

  Map<String, Object?> toJson() => {'id': id, 'name': name, 'size': size};
}

/// What the API calls the kind of an event that is a birthday, and of any other.
const birthdayKind = 'birthday';
const eventKind = 'event';

/// An event in full, with its times as the person typed them.
class Event {
  const Event({
    required this.id,
    required this.calendarId,
    required this.allDay,
    required this.start,
    required this.end,
    this.timeZone,
    this.endTimeZone,
    this.title = '',
    this.description = '',
    this.location = '',
    this.videoLink = '',
    this.colour,
    this.attachments = const [],
    this.busy = true,
    this.visibility = 'default',
    this.status = 'confirmed',
    this.revision = 1,
    this.rrule,
    this.seriesId,
    this.recurrenceId,
    this.reminders,
    this.detailsHidden = false,
    this.guests = const [],
    this.organizer,
    this.myAnswer,
    this.isReplyDue = false,
    this.guestsToTell = 0,
    this.kind = eventKind,
    this.birthYear,
  });

  factory Event.fromJson(Map<String, Object?> json) => Event(
    id: json['id'] as String,
    calendarId: json['calendar_id'] as String,
    allDay: json['all_day'] as bool,
    start: json['start'] as String,
    end: json['end'] as String,
    timeZone: json['time_zone'] as String?,
    endTimeZone: json['end_time_zone'] as String?,
    title: json['title'] as String,
    description: json['description'] as String,
    location: json['location'] as String,
    // A copy on the phone can be from before there were any.
    videoLink: json['video_link'] as String? ?? '',
    colour: json['colour'] as String?,
    // A copy on the phone can be from before there were any.
    attachments: readList(json['attachments'] ?? const [], Attachment.fromJson),
    busy: json['busy'] as bool,
    visibility: json['visibility'] as String,
    status: json['status'] as String,
    revision: json['revision'] as int,
    rrule: json['rrule'] as String?,
    seriesId: json['series_id'] as String?,
    recurrenceId: json['recurrence_id'] as String?,
    reminders: _readMinutes(json['reminders']),
    detailsHidden: json['details_hidden'] as bool? ?? false,
    // A copy on the phone can be from before there were any guests.
    guests: readList(json['guests'] ?? const [], Guest.fromJson),
    organizer: Organizer.orNull(json['organizer']),
    myAnswer: Answer.orNull(json['my_answer']),
    isReplyDue: json['is_reply_due'] as bool? ?? false,
    guestsToTell: json['guests_to_tell'] as int? ?? 0,
    // A copy on the phone can be from before there were birthdays.
    kind: json['kind'] as String? ?? eventKind,
    birthYear: json['birth_year'] as int?,
  );

  final String id;
  final String calendarId;
  final bool allDay;

  /// Like 2026-12-25T14:00 in [timeZone], or 2026-12-25 for an all-day event.
  final String start;

  /// Like [start]. An all-day event's end is the day after its last one.
  final String end;
  final String? timeZone;

  /// Null when it is [timeZone] too.
  final String? endTimeZone;
  final String title;
  final String description;
  final String location;

  /// Where the video call is, or empty.
  final String videoLink;

  /// Null for the calendar's colour.
  final String? colour;
  final List<Attachment> attachments;
  final bool busy;
  final String visibility;
  final String status;
  final int revision;

  /// How it repeats, like FREQ=WEEKLY;BYDAY=MO. Null when it doesn't.
  final String? rrule;

  /// Only for an occurrence of a repeating event that was changed by itself:
  /// its series, and the start it had there.
  final String? seriesId, recurrenceId;

  /// The person's own reminders for it, in minutes before the start. Null for
  /// those of its calendar.
  final List<int>? reminders;

  /// True when the person may only see when it is.
  final bool detailsHidden;

  /// Everyone who is invited, without the [organizer]. For a repeating event they
  /// are those of the whole series.
  final List<Guest> guests;

  /// Null without guests.
  final Organizer? organizer;

  /// What the person said to an invitation. Null for an event of their own.
  final Answer? myAnswer;

  /// True when the organizer doesn't know [myAnswer] yet.
  final bool isReplyDue;

  /// How many guests don't know yet how the event is now.
  final int guestsToTell;

  /// Whether the person may say who is invited.
  bool get canInvite => organizer?.isMe ?? true;

  /// What its guests are kept under, also for one occurrence.
  String get invitationId => seriesId ?? id;

  /// [eventKind] or [birthdayKind].
  final String kind;

  /// Only for a birthday. Null when nobody knows it.
  final int? birthYear;

  bool get isBirthday => kind == birthdayKind;

  /// A repeating event with the start and end of one of its times.
  Event occurrence(String recurrenceId) {
    final length = readDayOrClockTime(end).difference(readDayOrClockTime(start));
    final occurrenceEnd = readDayOrClockTime(recurrenceId).add(length);
    return Event.fromJson({
      ...toJson(),
      'start': recurrenceId,
      'end': allDay ? writeDay(occurrenceEnd) : writeClockTime(occurrenceEnd),
    });
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'calendar_id': calendarId,
    'all_day': allDay,
    'start': start,
    'end': end,
    'time_zone': timeZone,
    'end_time_zone': endTimeZone,
    'title': title,
    'description': description,
    'location': location,
    'video_link': videoLink,
    'colour': colour,
    'attachments': [for (final attachment in attachments) attachment.toJson()],
    'busy': busy,
    'visibility': visibility,
    'status': status,
    'revision': revision,
    'rrule': rrule,
    'series_id': seriesId,
    'recurrence_id': recurrenceId,
    'reminders': reminders,
    'details_hidden': detailsHidden,
    'guests': [for (final guest in guests) guest.toJson()],
    'organizer': organizer?.toJson(),
    'my_answer': myAnswer?.apiName,
    'is_reply_due': isReplyDue,
    'guests_to_tell': guestsToTell,
    'kind': kind,
    'birth_year': birthYear,
  };
}

/// One time that an event happens, with what a view needs to draw it.
class Instance {
  const Instance({
    required this.eventId,
    required this.calendarId,
    required this.title,
    required this.allDay,
    required this.start,
    required this.end,
    this.location = '',
    this.colour,
    this.status = 'confirmed',
    this.busy = true,
    this.seriesId,
    this.recurrenceId,
    this.reminders,
    this.detailsHidden = false,
    this.myAnswer,
    this.kind = eventKind,
    this.isWaiting = false,
  });

  factory Instance.fromJson(Map<String, Object?> json) => Instance(
    eventId: json['event_id'] as String,
    calendarId: json['calendar_id'] as String,
    title: json['title'] as String,
    location: json['location'] as String,
    colour: json['colour'] as String?,
    allDay: json['all_day'] as bool,
    start: _readDayOrMoment(json['start'] as String),
    end: _readDayOrMoment(json['end'] as String),
    status: json['status'] as String,
    busy: json['busy'] as bool,
    seriesId: json['series_id'] as String?,
    recurrenceId: json['recurrence_id'] as String?,
    reminders: _readMinutes(json['reminders']),
    detailsHidden: json['details_hidden'] as bool? ?? false,
    myAnswer: Answer.orNull(json['my_answer']),
    kind: json['kind'] as String? ?? eventKind,
  );

  final String eventId;
  final String calendarId;
  final String title;
  final String location;
  final String? colour;
  final bool allDay;

  /// A UTC moment, or for an all-day event the day at 00:00 UTC.
  final DateTime start;

  /// Like [start]. An all-day event's end is the day after its last one.
  final DateTime end;
  final String status;
  final bool busy;

  /// The repeating event it belongs to, and which occurrence it is. Both are
  /// null when nothing repeats.
  final String? seriesId, recurrenceId;

  /// The person's own reminders for it, or null for those of its calendar.
  final List<int>? reminders;

  /// True when the person may only see when it is.
  final bool detailsHidden;

  /// What the person said to an invitation. Null for an event of their own.
  final Answer? myAnswer;

  bool get isCancelled => status == 'cancelled';

  /// Whether the person should still answer an invitation.
  bool get needsAnswer => myAnswer == Answer.needsAction && !isCancelled;

  /// Whether it won't happen for the person.
  bool get isOff => myAnswer == Answer.declined || isCancelled;

  /// [eventKind] or [birthdayKind].
  final String kind;

  bool get isBirthday => kind == birthdayKind;

  /// True while home doesn't have it like this yet.
  final bool isWaiting;

  /// This, still waiting to be sent, at another time when one is given.
  Instance waiting({DateTime? start, DateTime? end}) => Instance(
    eventId: eventId,
    calendarId: calendarId,
    title: title,
    location: location,
    colour: colour,
    allDay: allDay,
    start: start ?? this.start,
    end: end ?? this.end,
    status: status,
    busy: busy,
    seriesId: seriesId,
    recurrenceId: recurrenceId,
    reminders: reminders,
    detailsHidden: detailsHidden,
    myAnswer: myAnswer,
    kind: kind,
    isWaiting: true,
  );

  Map<String, Object?> toJson() => {
    'event_id': eventId,
    'calendar_id': calendarId,
    'title': title,
    'location': location,
    'colour': colour,
    'all_day': allDay,
    'start': _writeDayOrMoment(start, isDay: allDay),
    'end': _writeDayOrMoment(end, isDay: allDay),
    'status': status,
    'busy': busy,
    'series_id': seriesId,
    'recurrence_id': recurrenceId,
    'reminders': reminders,
    'details_hidden': detailsHidden,
    'my_answer': myAnswer?.apiName,
    'kind': kind,
  };
}

String _writeDayOrMoment(DateTime time, {required bool isDay}) =>
    isDay ? writeDay(time) : '${time.toIso8601String().substring(0, 19)}Z';

/// An open task from Kevin Tasks, on its day.
class DayTask {
  const DayTask({required this.id, required this.title, required this.day, this.time});

  factory DayTask.fromJson(Map<String, Object?> json) => DayTask(
    id: json['id'] as String,
    title: json['title'] as String,
    day: readDayOrClockTime(json['date'] as String),
    time: json['time'] as String?,
  );

  final String id;
  final String title;
  final DateTime day;

  /// A clock time like "18:00", or null for a task without one.
  final String? time;
}

/// The tasks of some days, and whether this home has Kevin Tasks at all.
class DayTasks {
  const DayTasks({required this.isOn, this.canChange = false, this.website, this.tasks = const []});

  factory DayTasks.fromJson(Map<String, Object?> json) => DayTasks(
    isOn: json['is_on'] as bool,
    // An older server only shows them.
    canChange: json['can_change'] as bool? ?? false,
    website: json['website'] as String?,
    tasks: readList(json['tasks'], DayTask.fromJson),
  );

  final bool isOn;

  /// Whether tasks can be added, finished and moved from here.
  final bool canChange;

  /// Where a browser opens Kevin Tasks. Null when home has no address for it.
  final String? website;
  final List<DayTask> tasks;
}

/// Reads each item of a JSON list.
List<T> readList<T>(Object? items, T Function(Map<String, Object?>) read) {
  final list = <T>[];
  for (final item in items as List) {
    list.add(read(item as Map<String, Object?>));
  }
  return list;
}

/// What a search found, the nearest to now first. See /v1/search.
class SearchResults {
  const SearchResults({required this.upcoming, required this.earlier});

  factory SearchResults.fromJson(Map<String, Object?> json) => SearchResults(
    upcoming: readList(json['upcoming'], Instance.fromJson),
    earlier: readList(json['earlier'], Instance.fromJson),
  );

  final List<Instance> upcoming, earlier;
}

/// Something in the trash, which can still be restored.
class DeletedEvent {
  const DeletedEvent({required this.deletedAt, required this.instance});

  factory DeletedEvent.fromJson(Map<String, Object?> json) => DeletedEvent(
    deletedAt: DateTime.parse(json['deleted_at'] as String),
    instance: Instance.fromJson(json['instance'] as Map<String, Object?>),
  );

  /// A UTC moment.
  final DateTime deletedAt;
  final Instance instance;

  bool get _isOfSeries => instance.eventId == instance.seriesId;

  /// Which occurrence of a repeating event was deleted. Null for a whole event.
  String? get recurrenceId => _isOfSeries ? instance.recurrenceId : null;

  bool get isWholeSeries => _isOfSeries && instance.recurrenceId == null;
}

/// What is new since the last time, for the app's own copy. See /v1/sync.
class Changes {
  const Changes({
    required this.cursor,
    required this.reset,
    required this.settings,
    required this.calendars,
    this.shareRequests = const [],
    this.eventIds = const {},
    this.events = const [],
    this.instances = const [],
  });

  factory Changes.fromJson(Map<String, Object?> json) => Changes(
    cursor: json['cursor'] as String,
    reset: json['reset'] as bool,
    settings: Settings.fromJson(json['settings'] as Map<String, Object?>),
    calendars: readList(json['calendars'], Calendar.fromJson),
    shareRequests: readList(json['share_requests'] ?? const [], ShareRequest.fromJson),
    eventIds: (json['event_ids'] as List).cast<String>().toSet(),
    events: readList(json['events'], Event.fromJson),
    instances: readList(json['instances'], Instance.fromJson),
  );

  final String cursor;

  /// True when the app has to load all months again.
  final bool reset;
  final Settings settings;

  /// All of the person's calendars.
  final List<Calendar> calendars;

  /// Who asks this person to share a calendar.
  final List<ShareRequest> shareRequests;

  /// The events that changed, and those of them that are not deleted.
  final Set<String> eventIds;
  final List<Event> events;

  /// When the changed events happen now.
  final List<Instance> instances;
}

/// A phone's own copy from an older version of the app has no reminders.
List<int>? _readMinutes(Object? minutes) => (minutes as List?)?.cast<int>();

DateTime _readDayOrMoment(String text) {
  final isDay = !text.contains('T');
  return DateTime.parse(isDay ? '${text}T00:00:00Z' : text);
}

/// A zone's distance from UTC, from a moment on.
class ZoneOffset {
  const ZoneOffset({required this.from, required this.minutes});

  factory ZoneOffset.fromJson(Map<String, Object?> json) => ZoneOffset(
    from: DateTime.parse(json['from'] as String),
    minutes: json['offset_minutes'] as int,
  );

  final DateTime from;
  final int minutes;

  Map<String, Object?> toJson() => {
    'from': _writeDayOrMoment(from, isDay: false),
    'offset_minutes': minutes,
  };
}

/// A time zone and how far it is ahead of UTC on some day.
class Zone {
  const Zone({required this.name, required this.offsetMinutes});

  factory Zone.fromJson(Map<String, Object?> json) =>
      Zone(name: json['name'] as String, offsetMinutes: json['offset_minutes'] as int);

  /// Like Europe/Paris.
  final String name;
  final int offsetMinutes;
}
