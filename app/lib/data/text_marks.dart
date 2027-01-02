// The marks for bold, italic, links and lists in a description. It is stored as
// plain text with the marks, so it stays readable in other calendar apps.
import 'web_links.dart';

const boldMark = '**';
const italicMark = '_';
const bulletMark = '- ';

/// A part of a text with one look. All [text]s together are the whole text.
class TextRun {
  const TextRun(
    this.text, {
    this.shown,
    this.isMark = false,
    this.isBold = false,
    this.isItalic = false,
    this.link,
  });

  final String text;

  /// What a reader sees instead of [text].
  final String? shown;
  final bool isMark;
  final bool isBold;
  final bool isItalic;

  /// Where a tap goes.
  final Uri? link;

  String get words => shown ?? text;

  TextRun withLink(Uri link) =>
      TextRun(text, shown: shown, isMark: isMark, isBold: isBold, isItalic: isItalic, link: link);
}

/// The look of the text around a part.
typedef _Look = ({bool isBold, bool isItalic});

// The lengths have a limit because anyone can write in a shared event, and a
// long line of half marks would take seconds.
final _inlineMarks = RegExp(
  r'\[(?<linkWords>[^\[\]\n]{1,1000})\]'
  r'\((?<linkAddress>https?://(?:[^\s<>"()]|\([^\s<>"()]*\)){1,2000})\)'
  r'|(?<address>https?://[^\s<>"]+)'
  r'|\*\*(?=[^\s*])(?<bold>.{1,1000}?)(?<=[^\s*])\*\*'
  r'|(?<![\p{L}\p{N}_])_(?=[^\s_])(?<italic>.{1,1000}?)(?<=[^\s_])_(?![\p{L}\p{N}_])',
  caseSensitive: false,
  unicode: true,
);

final _bullet = RegExp(r'^( *)- (?=\S)');

/// Splits [text] at its marks and web addresses.
List<TextRun> readMarks(String text) {
  final runs = <TextRun>[];
  for (final (index, line) in text.split('\n').indexed) {
    if (index > 0) runs.add(const TextRun('\n'));
    final bullet = _bullet.firstMatch(line);
    if (bullet != null) {
      runs.add(TextRun(bullet[0]!, shown: '${bullet[1]}•  ', isMark: true));
    }
    _readInline(line.substring(bullet?.end ?? 0), (isBold: false, isItalic: false), runs);
  }
  return runs;
}

/// Splits [text] at its web addresses only.
List<TextRun> readLinks(String text) {
  final runs = <TextRun>[];
  _addWithLinks(text, (isBold: false, isItalic: false), runs);
  return runs;
}

/// What a reader sees of [text].
String withoutMarks(String text) => readMarks(text).map((run) => run.words).join();

void _readInline(String text, _Look look, List<TextRun> runs) {
  var plainStart = 0;
  for (final match in _inlineMarks.allMatches(text)) {
    _addPlain(text.substring(plainStart, match.start), look, runs);
    plainStart = match.end;
    final bold = match.namedGroup('bold');
    final italic = match.namedGroup('italic');
    if (bold != null) {
      _addMarked(bold, boldMark, (isBold: true, isItalic: look.isItalic), runs);
    } else if (italic != null) {
      _addMarked(italic, italicMark, (isBold: look.isBold, isItalic: true), runs);
    } else if (match.namedGroup('address') != null) {
      _addWithLinks(match[0]!, look, runs);
    } else {
      _addNamedLink(match, look, runs);
    }
  }
  _addPlain(text.substring(plainStart), look, runs);
}

void _addMarked(String inside, String mark, _Look look, List<TextRun> runs) {
  final markRun = TextRun(mark, shown: '', isMark: true);
  runs.add(markRun);
  _readInline(inside, look, runs);
  runs.add(markRun);
}

/// Adds "[words](address)", or only its text when the address makes no sense.
void _addNamedLink(RegExpMatch match, _Look look, List<TextRun> runs) {
  final words = match.namedGroup('linkWords')!;
  final address = match.namedGroup('linkAddress')!;
  final link = Uri.tryParse(address);
  if (link == null || link.host.isEmpty) {
    _addPlain(match[0]!, look, runs);
    return;
  }
  runs.add(const TextRun('[', shown: '', isMark: true));
  final wordRuns = <TextRun>[];
  _readInline(words, look, wordRuns);
  for (final run in wordRuns) {
    // Words that are an address of their own still lead to the link's.
    runs.add(run.isMark ? run : run.withLink(link));
  }
  runs.add(TextRun(']($address)', shown: '', isMark: true));
}

void _addWithLinks(String text, _Look look, List<TextRun> runs) {
  var plainStart = 0;
  for (final link in findWebLinks(text)) {
    _addPlain(text.substring(plainStart, link.start), look, runs);
    runs.add(TextRun(link.words, isBold: look.isBold, isItalic: look.isItalic, link: link.address));
    plainStart = link.end;
  }
  _addPlain(text.substring(plainStart), look, runs);
}

void _addPlain(String text, _Look look, List<TextRun> runs) {
  if (text.isEmpty) return;
  runs.add(TextRun(text, isBold: look.isBold, isItalic: look.isItalic));
}
