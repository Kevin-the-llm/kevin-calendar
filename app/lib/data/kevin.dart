// What Kevin, the household's own model, says to the calendar.
import 'models.dart';

/// A part of a draft that Kevin can be unsure of. The names are the API's.
enum DraftPart {
  title('title'),
  day('day'),
  start('start'),
  end('end'),
  repeat('repeat'),
  location('place');

  const DraftPart(this.words);

  /// What the app calls it.
  final String words;
}

/// The event that Kevin read in a sentence. Nothing of it is saved yet.
class KevinDraft {
  const KevinDraft({
    required this.title,
    required this.allDay,
    required this.start,
    required this.end,
    this.rrule,
    this.location = '',
    this.unsure = const {},
  });

  factory KevinDraft.fromJson(Map<String, Object?> json) {
    final draft = json['draft'] as Map<String, Object?>;
    final unsureNames = (json['unsure'] as List).toSet();
    return KevinDraft(
      title: draft['title'] as String,
      allDay: draft['all_day'] as bool,
      start: draft['start'] as String,
      end: draft['end'] as String,
      rrule: draft['rrule'] as String?,
      location: draft['location'] as String,
      unsure: {
        for (final part in DraftPart.values)
          if (unsureNames.contains(part.name)) part,
      },
    );
  }

  final String title;
  final bool allDay;

  /// Written as in an [Event]: days or clock times, and the end of an all-day
  /// event is the day after its last one.
  final String start, end;
  final String? rrule;
  final String location;

  /// What the person should look at again.
  final Set<DraftPart> unsure;
}

/// The switch for what Kevin remembers of the person's events.
class KevinMemory {
  const KevinMemory({required this.isAvailable, required this.isOn});

  factory KevinMemory.fromJson(Map<String, Object?> json) =>
      KevinMemory(isAvailable: json['available'] as bool, isOn: json['on'] as bool);

  /// False when this home server has no inbox for Kevin.
  final bool isAvailable;
  final bool isOn;
}

/// What Kevin says to a question, and the events that he used.
class KevinAnswer {
  const KevinAnswer({required this.answer, required this.sources});

  factory KevinAnswer.fromJson(Map<String, Object?> json) => KevinAnswer(
    answer: json['answer'] as String,
    sources: readList(json['sources'], Instance.fromJson),
  );

  final String answer;
  final List<Instance> sources;
}
