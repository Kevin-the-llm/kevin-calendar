// What the buttons above a description do to its text and selection.
import 'package:flutter/services.dart';

import '../data/text_marks.dart';

final _letterOrDigit = RegExp(r'[\p{L}\p{N}]', unicode: true);
final _listMark = RegExp(r'^( *)(- |(\d{1,6})\. )');

/// Makes the selected words bold or italic with [mark], or plain again. Without
/// a selection it is the word at the cursor, or what is typed next.
TextEditingValue toggleMark(TextEditingValue value, String mark) {
  final text = value.text;
  final (start, end) = _findWords(value);
  final outside = _findMarkOutside(text, start, end, mark);
  if (outside != null) {
    final (before, after) = outside;
    final plain =
        text.substring(0, before) +
        text.substring(before + mark.length, after) +
        text.substring(after + mark.length);
    return _select(plain, start - mark.length, end - mark.length);
  }
  final marked = _markLines(text.substring(start, end), mark);
  final newText = text.replaceRange(start, end, marked);
  if (!marked.contains('\n')) {
    return _select(newText, start + mark.length, start + marked.length - mark.length);
  }
  return _select(newText, start, start + marked.length);
}

/// The selection without spaces at its ends, and with all of the words in it.
(int, int) _findWords(TextEditingValue value) {
  final text = value.text;
  final selection = value.selection;
  var start = selection.isValid ? selection.start : text.length;
  var end = selection.isValid ? selection.end : text.length;
  while (start < end && text[start].trim().isEmpty) {
    start++;
  }
  while (end > start && text[end - 1].trim().isEmpty) {
    end--;
  }
  while (start > 0 && _letterOrDigit.hasMatch(text[start - 1])) {
    start--;
  }
  while (end < text.length && _letterOrDigit.hasMatch(text[end])) {
    end++;
  }
  return _leaveMarksOut(text, start, end);
}

/// The selection without the marks at its ends, if it is a marked text as a whole.
(int, int) _leaveMarksOut(String text, int start, int end) {
  for (final mark in const [boldMark, italicMark, boldMark]) {
    if (!_isMarked(text.substring(start, end), mark)) continue;
    start += mark.length;
    end -= mark.length;
  }
  return (start, end);
}

/// Whether [words] are one line between two of [mark]. "**a** or **b**" isn't.
bool _isMarked(String words, String mark) {
  if (words.length <= 2 * mark.length || words.contains('\n')) return false;
  if (!words.startsWith(mark) || !words.endsWith(mark)) return false;
  return !_withoutEnds(words, mark).contains(mark);
}

String _withoutEnds(String words, String mark) =>
    words.substring(mark.length, words.length - mark.length);

/// Where [mark] stands on both sides of the words, maybe with the other mark in
/// between. Returns null when it doesn't.
(int, int)? _findMarkOutside(String text, int start, int end, String mark) {
  var before = start;
  var after = end;
  while (true) {
    final found = _markOnBothSides(text, before, after);
    if (found == null) return null;
    before -= found.length;
    if (found == mark) return (before, after);
    after += found.length;
  }
}

String? _markOnBothSides(String text, int start, int end) {
  for (final mark in const [boldMark, italicMark]) {
    if (text.substring(0, start).endsWith(mark) && text.startsWith(mark, end)) return mark;
  }
  return null;
}

/// Marks each line by itself, because a mark ends with its line. Lines that are
/// all marked become plain.
String _markLines(String words, String mark) {
  if (!words.contains('\n')) return '$mark$words$mark';
  final lines = words.split('\n');
  final isPlain = lines.any((line) {
    final (_, rest) = _splitListMark(line);
    return rest.isNotEmpty && !_isMarked(rest, mark);
  });
  final newLines = <String>[];
  for (final line in lines) {
    final (listMark, rest) = _splitListMark(line);
    if (rest.isEmpty) {
      newLines.add(line);
    } else if (!isPlain) {
      newLines.add('$listMark${_withoutEnds(rest, mark)}');
    } else if (_isMarked(rest, mark)) {
      newLines.add(line);
    } else {
      newLines.add('$listMark$mark$rest$mark');
    }
  }
  return newLines.join('\n');
}

/// Splits a line into its "- " or "1. ", if it has one, and its words.
(String, String) _splitListMark(String line) {
  final listMark = _listMark.firstMatch(line)?[0] ?? '';
  return (listMark, line.substring(listMark.length).trim());
}

/// Makes the selected lines a list, or plain lines again if they are one.
TextEditingValue toggleList(TextEditingValue value, {required bool isNumbered}) {
  final text = value.text;
  final selection = value.selection;
  final selectionStart = selection.isValid ? selection.start : text.length;
  final selectionEnd = selection.isValid ? selection.end : text.length;
  final start = text.substring(0, selectionStart).lastIndexOf('\n') + 1;
  final nextBreak = text.indexOf('\n', selectionEnd);
  final end = nextBreak == -1 ? text.length : nextBreak;
  final lines = text.substring(start, end).split('\n');

  final isListAlready = lines.every((line) => _isListLine(line, isNumbered: isNumbered));
  final newLines = <String>[];
  for (final (index, line) in lines.indexed) {
    final words = line.replaceFirst(_listMark, '');
    final listMark = isNumbered ? '${index + 1}. ' : bulletMark;
    newLines.add(isListAlready ? words : '$listMark$words');
  }
  final block = newLines.join('\n');
  final newText = text.replaceRange(start, end, block);
  final newEnd = start + block.length;
  return _select(newText, lines.length == 1 ? newEnd : start, newEnd);
}

bool _isListLine(String line, {required bool isNumbered}) {
  final listMark = _listMark.firstMatch(line);
  if (listMark == null) return false;
  return (listMark[3] != null) == isNumbered;
}

/// Puts a link in place of the selection.
TextEditingValue insertLink(TextEditingValue value, {required String words, required Uri address}) {
  final text = value.text;
  final selection = value.selection;
  final start = selection.isValid ? selection.start : text.length;
  final end = selection.isValid ? selection.end : text.length;
  // Brackets would end the words or the address too early.
  final safeWords = words.replaceAll(RegExp(r'[\[\]\n]'), ' ').trim();
  final safeAddress = '$address'.replaceAll('(', '%28').replaceAll(')', '%29');
  final link = safeWords.isEmpty ? safeAddress : '[$safeWords]($safeAddress)';
  return _select(text.replaceRange(start, end, link), start + link.length, start + link.length);
}

TextEditingValue _select(String text, int start, int end) => TextEditingValue(
  text: text,
  selection: TextSelection(baseOffset: start, extentOffset: end),
);

/// Starts the next item of a list on Enter. Enter on an empty item ends the list.
class ListContinuer extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final breakAt = newValue.selection.baseOffset - 1;
    if (!_isOnlyEnter(oldValue, newValue, breakAt)) return newValue;
    final text = newValue.text;
    final lineStart = text.substring(0, breakAt).lastIndexOf('\n') + 1;
    final line = text.substring(lineStart, breakAt);
    final listMark = _listMark.firstMatch(line);
    if (listMark == null) return newValue;
    if (listMark.end == line.length) {
      return _select(text.replaceRange(lineStart, breakAt + 1, ''), lineStart, lineStart);
    }
    final number = listMark[3];
    final nextMark = number == null ? bulletMark : '${int.parse(number) + 1}. ';
    final nextStart = '${listMark[1]}$nextMark';
    final cursor = breakAt + 1 + nextStart.length;
    return _select(text.replaceRange(breakAt + 1, breakAt + 1, nextStart), cursor, cursor);
  }

  bool _isOnlyEnter(TextEditingValue oldValue, TextEditingValue newValue, int breakAt) {
    if (breakAt < 0 || newValue.text.length != oldValue.text.length + 1) return false;
    return newValue.text[breakAt] == '\n' &&
        newValue.text.replaceRange(breakAt, breakAt + 1, '') == oldValue.text;
  }
}
