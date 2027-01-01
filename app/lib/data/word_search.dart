// Searching what the app has, for the demo and for a phone away from home. The
// service searches descriptions too, and all years.
import 'models.dart';

final _word = RegExp(r'[\p{L}\p{N}]+', unicode: true);

List<String> _listWords(String text) => [
  for (final match in _word.allMatches(text.toLowerCase())) match[0]!,
];

/// Finds the [instances] whose title and place have every word of [query], or a
/// word that begins with it. Of a repeating event it returns the next time and
/// the last one. [today] is the person's day, for all-day events.
SearchResults searchInstances(
  Iterable<Instance> instances,
  String query, {
  required DateTime now,
  required DateTime today,
  String? calendarId,
  DateTime? firstDay,
  DateTime? dayAfter,
}) {
  final queryWords = _listWords(query);
  if (queryWords.isEmpty) return const SearchResults(upcoming: [], earlier: []);
  final nextByEvent = <String, Instance>{};
  final lastByEvent = <String, Instance>{};
  for (final instance in instances) {
    if (calendarId != null && instance.calendarId != calendarId) continue;
    if (firstDay != null && !instance.end.isAfter(firstDay)) continue;
    if (dayAfter != null && !instance.start.isBefore(dayAfter)) continue;
    if (!_hasWords('${instance.title} ${instance.location}', queryWords)) continue;
    final isOver = !instance.end.isAfter(instance.allDay ? today : now);
    if (isOver) {
      final last = lastByEvent[instance.eventId];
      final isLater = last == null || instance.start.isAfter(last.start);
      if (isLater) lastByEvent[instance.eventId] = instance;
    } else {
      final next = nextByEvent[instance.eventId];
      final isSooner = next == null || instance.start.isBefore(next.start);
      if (isSooner) nextByEvent[instance.eventId] = instance;
    }
  }
  final upcoming = nextByEvent.values.toList();
  final earlier = lastByEvent.values.toList();
  upcoming.sort((first, second) => first.start.compareTo(second.start));
  earlier.sort((first, second) => second.start.compareTo(first.start));
  return SearchResults(upcoming: upcoming, earlier: earlier);
}

/// Whether [text] has every word of [query], or a word that begins with it.
bool hasAllWords(String text, String query) {
  final queryWords = _listWords(query);
  return queryWords.isNotEmpty && _hasWords(text, queryWords);
}

bool _hasWords(String text, List<String> queryWords) {
  final words = _listWords(text);
  return queryWords.every((queryWord) => words.any((word) => word.startsWith(queryWord)));
}
