// Finding the web addresses in what a person or another calendar wrote.

final _webAddress = RegExp(r'''https?://[^\s<>"]+''', caseSensitive: false);

/// Marks that end a sentence, not the address before them.
const _sentenceEnds = '.,;:!?\'*]';

/// A web address in a text, and where it is.
class WebLink {
  const WebLink({required this.start, required this.words, required this.address});

  final int start;

  /// The address as it was written.
  final String words;
  final Uri address;

  int get end => start + words.length;
}

/// The web addresses in [text], the first one first.
List<WebLink> findWebLinks(String text) {
  final links = <WebLink>[];
  for (final match in _webAddress.allMatches(text)) {
    final words = _withoutSentenceEnd(match[0]!);
    final address = Uri.tryParse(words);
    if (address == null || address.host.isEmpty) continue;
    links.add(WebLink(start: match.start, words: words, address: address));
  }
  return links;
}

/// An address is often in brackets, but it can also have brackets of its own.
String _withoutSentenceEnd(String words) {
  var end = words.length;
  while (end > 0) {
    final last = words[end - 1];
    final closesSentence = last == ')' && _closesMoreThanItOpens(words.substring(0, end));
    if (!closesSentence && !_sentenceEnds.contains(last)) break;
    end--;
  }
  return words.substring(0, end);
}

/// The web address that a person typed, maybe without "https://". Returns null
/// when it isn't one.
Uri? readTypedWebAddress(String typed) {
  final words = typed.trim();
  final hasScheme = words.contains('://');
  final address = hasScheme ? words : 'https://$words';
  final links = findWebLinks(address);
  if (links.length != 1 || links.single.words != address) return null;
  return links.single.address;
}

bool _closesMoreThanItOpens(String words) {
  final openingCount = '('.allMatches(words).length;
  final closingCount = ')'.allMatches(words).length;
  return closingCount > openingCount;
}
