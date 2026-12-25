// The JSON of shared/api/openapi.yaml as Dart classes.

class Person {
  const Person({required this.id, required this.name});

  factory Person.fromJson(Map<String, Object?> json) =>
      Person(id: json['id'] as String, name: json['name'] as String);

  final String id;
  final String name;
}

class Me {
  const Me({required this.user, required this.household});

  factory Me.fromJson(Map<String, Object?> json) {
    final household = <Person>[];
    for (final person in json['household'] as List) {
      household.add(Person.fromJson(person as Map<String, Object?>));
    }
    return Me(user: Person.fromJson(json['user'] as Map<String, Object?>), household: household);
  }

  final Person user;

  /// The other people who use this server.
  final List<Person> household;
}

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
    this.weekStart = 'monday',
    this.timeFormat = '12h',
    this.defaultView = 'automatic',
    this.customViewDays = 4,
    this.eventLengthMinutes = 60,
    this.showWeekends = true,
    this.showWeekNumbers = false,
    this.showDeclinedEvents = true,
    this.dimPastEvents = true,
    this.theme = 'system',
  });

  factory Settings.fromJson(Map<String, Object?> json) => Settings(
    timeZone: json['time_zone'] as String,
    secondaryTimeZone: json['secondary_time_zone'] as String?,
    weekStart: json['week_start'] as String,
    timeFormat: json['time_format'] as String,
    defaultView: json['default_view'] as String,
    customViewDays: json['custom_view_days'] as int,
    eventLengthMinutes: json['event_length_minutes'] as int,
    showWeekends: json['show_weekends'] as bool,
    showWeekNumbers: json['show_week_numbers'] as bool,
    showDeclinedEvents: json['show_declined_events'] as bool,
    dimPastEvents: json['dim_past_events'] as bool,
    theme: json['theme'] as String,
  );

  final String timeZone;
  final String? secondaryTimeZone;
  final String weekStart;
  final String timeFormat;
  final String defaultView;
  final int customViewDays;
  final int eventLengthMinutes;
  final bool showWeekends;
  final bool showWeekNumbers;
  final bool showDeclinedEvents;
  final bool dimPastEvents;
  final String theme;

  Map<String, Object?> toJson() => {
    'time_zone': timeZone,
    'secondary_time_zone': secondaryTimeZone,
    'week_start': weekStart,
    'time_format': timeFormat,
    'default_view': defaultView,
    'custom_view_days': customViewDays,
    'event_length_minutes': eventLengthMinutes,
    'show_weekends': showWeekends,
    'show_week_numbers': showWeekNumbers,
    'show_declined_events': showDeclinedEvents,
    'dim_past_events': dimPastEvents,
    'theme': theme,
  };
}
