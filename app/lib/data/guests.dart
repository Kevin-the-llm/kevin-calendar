// Who is invited to an event, as in shared/api/openapi.yaml.
import 'models.dart';

/// What someone said to an invitation. The names are the API's.
enum Answer {
  needsAction('needs_action'),
  accepted('accepted'),
  tentative('tentative'),
  declined('declined');

  const Answer(this.apiName);

  final String apiName;

  /// A newer server can have an answer that this app doesn't know.
  static Answer fromName(Object? name) {
    for (final answer in values) {
      if (answer.apiName == name) return answer;
    }
    return needsAction;
  }

  /// Null stays null.
  static Answer? orNull(Object? name) => name == null ? null : fromName(name);
}

class Guest {
  const Guest({
    required this.address,
    this.name = '',
    this.isOptional = false,
    this.answer = Answer.needsAction,
    this.note = '',
  });

  factory Guest.fromJson(Map<String, Object?> json) => Guest(
    address: json['address'] as String,
    name: json['name'] as String? ?? '',
    isOptional: json['is_optional'] as bool? ?? false,
    answer: Answer.fromName(json['answer']),
    note: json['note'] as String? ?? '',
  );

  final String address;
  final String name;
  final bool isOptional;
  final Answer answer;

  /// What they wrote with their answer.
  final String note;

  /// The name, or the address of someone without one.
  String get shownName => name.isEmpty ? address : name;

  /// The same person, who can stay away or not.
  Guest withOptional(bool isOptional) =>
      Guest(address: address, name: name, isOptional: isOptional, answer: answer, note: note);

  /// The same person for another event, which they didn't answer yet.
  Guest invitedAnew() => Guest(address: address, name: name, isOptional: isOptional);

  Map<String, Object?> toJson() => {
    'address': address,
    'name': name,
    'is_optional': isOptional,
    'answer': answer.apiName,
    'note': note,
  };
}

/// Who invites the guests of an event.
class Organizer {
  const Organizer({required this.address, required this.name, this.isMe = false});

  factory Organizer.fromJson(Map<String, Object?> json) => Organizer(
    address: json['address'] as String,
    name: json['name'] as String,
    isMe: json['is_me'] as bool? ?? false,
  );

  static Organizer? orNull(Object? json) =>
      json == null ? null : Organizer.fromJson(json as Map<String, Object?>);

  final String address;
  final String name;
  final bool isMe;

  String get shownName => name.isEmpty ? address : name;

  Map<String, Object?> toJson() => {'address': address, 'name': name, 'is_me': isMe};
}

final _wholeAddress = RegExp(r'^[^\s@<>"]+@[^\s@<>"]+$');

/// Reads a typed email address. Null for anything else.
Guest? readGuest(String text) {
  final address = text.trim().toLowerCase();
  return _wholeAddress.hasMatch(address) ? Guest(address: address) : null;
}

/// The guest that someone at home is. Their id is made of their address.
Guest guestOf(Person person) => Guest(address: person.id.replaceFirst('u_', ''), name: person.name);

/// When someone is busy, in UTC.
class BusyPerson {
  const BusyPerson({required this.address, required this.isKnown, required this.times});

  factory BusyPerson.fromJson(Map<String, Object?> json) => BusyPerson(
    address: json['address'] as String,
    isKnown: json['is_known'] as bool,
    times: readList(json['busy'], BusyTime.fromJson),
  );

  final String address;

  /// False for someone who has no calendar at this home.
  final bool isKnown;
  final List<BusyTime> times;
}

/// A span of time in which someone can't come.
class BusyTime {
  const BusyTime(this.start, this.end);

  factory BusyTime.fromJson(Map<String, Object?> json) =>
      BusyTime(DateTime.parse(json['start'] as String), DateTime.parse(json['end'] as String));

  final DateTime start, end;

  bool overlaps(DateTime otherStart, DateTime otherEnd) =>
      start.isBefore(otherEnd) && otherStart.isBefore(end);
}

/// A guest, and when they are busy on the person's own clock.
class BusyGuest {
  const BusyGuest(this.guest, {required this.isKnown, required this.times});

  final Guest guest;

  /// False when nobody here knows their calendar.
  final bool isKnown;
  final List<BusyTime> times;
}
