// The people at home, and what they share, as in shared/api/openapi.yaml.

/// Stands for all people at home where the id of one is expected.
const everyoneId = 'everyone';

class Person {
  const Person({required this.id, required this.name});

  factory Person.fromJson(Map<String, Object?> json) =>
      Person(id: json['id'] as String, name: json['name'] as String);

  final String id;
  final String name;

  Map<String, Object?> toJson() => {'id': id, 'name': name};
}

class Me {
  const Me({
    required this.user,
    required this.household,
    this.offersFamily = false,
    this.googleClientId,
    this.videoCallSite,
  });

  factory Me.fromJson(Map<String, Object?> json) {
    final household = <Person>[];
    for (final person in json['household'] as List) {
      household.add(Person.fromJson(person as Map<String, Object?>));
    }
    return Me(
      user: Person.fromJson(json['user'] as Map<String, Object?>),
      household: household,
      offersFamily: json['offers_family'] as bool? ?? false,
      googleClientId: json['google_client_id'] as String?,
      videoCallSite: json['video_call_site'] as String?,
    );
  }

  final Person user;

  /// The other people who use this server.
  final List<Person> household;

  /// Whether to offer the person a calendar for everyone at home.
  final bool offersFamily;

  /// Home's own client at Google. Null when home can't import from there.
  final String? googleClientId;

  /// Where any name is a new video call. Null when home has no such site.
  final String? videoCallSite;
}

/// What a person may do with a calendar. The names are the API's.
enum Role {
  owner,
  manage,
  write,
  read,
  freebusy;

  /// A newer server can have a role that this app doesn't know.
  static Role fromName(Object? name) => values.asNameMap()[name] ?? read;

  /// Null stays null.
  static Role? orNull(Object? name) => name == null ? null : fromName(name);

  /// Whether they may change the calendar itself and share it.
  bool get canManage => this == owner || this == manage;

  /// Whether they may change its events.
  bool get canWrite => canManage || this == write;
}

/// Someone who has a calendar.
class Share {
  const Share(this.person, this.role);

  factory Share.fromJson(Map<String, Object?> json) =>
      Share(Person.fromJson(json['person'] as Map<String, Object?>), Role.fromName(json['role']));

  final Person person;
  final Role role;
}

class Shares {
  const Shares(this.shares, {this.everyone});

  factory Shares.fromJson(Map<String, Object?> json) => Shares([
    for (final share in json['shares'] as List) Share.fromJson(share as Map<String, Object?>),
  ], everyone: Role.orNull(json['everyone']));

  /// Everyone who has the calendar, the owner first.
  final List<Share> shares;

  /// The role of people who sign in for the first time later. Null for none.
  final Role? everyone;
}

/// Someone who asks this person to share a calendar.
class ShareRequest {
  const ShareRequest({required this.id, required this.person});

  factory ShareRequest.fromJson(Map<String, Object?> json) => ShareRequest(
    id: json['id'] as String,
    person: Person.fromJson(json['person'] as Map<String, Object?>),
  );

  final String id;
  final Person person;
}
