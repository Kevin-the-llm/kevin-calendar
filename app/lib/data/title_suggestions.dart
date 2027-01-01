// The titles that a person used before, to finish the one that they type.
import 'models.dart';
import 'word_search.dart';

/// More would push the rest of the form off a phone's screen.
const _mostSuggestions = 3;

/// One letter fits too many titles to be of help.
const _fewestLetters = 2;

/// The titles of [pastInstances] that have every word of [typed], the last used
/// first.
List<String> suggestTitles(Iterable<Instance> pastInstances, String typed) {
  final wanted = typed.trim();
  if (wanted.length < _fewestLetters) return const [];
  final matches = pastInstances.where((it) => hasAllWords(it.title, wanted)).toList();
  matches.sort((first, second) => second.start.compareTo(first.start));
  // What is typed already is no suggestion.
  final seen = {wanted.toLowerCase()};
  final titles = <String>[];
  for (final instance in matches) {
    final title = instance.title.trim();
    if (!seen.add(title.toLowerCase())) continue;
    titles.add(title);
    if (titles.length == _mostSuggestions) break;
  }
  return titles;
}
