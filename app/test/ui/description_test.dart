// Writing a description with bold, lists and links.
import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/text_marks.dart';
import 'package:kevincalendar/ui/mark_edits.dart';
import 'package:material_ui/material_ui.dart';

import 'app_for_tests.dart';

/// Reads a text in which | stands at the cursor, or at both ends of a selection.
TextEditingValue _read(String marked) {
  final start = marked.indexOf('|');
  final end = marked.lastIndexOf('|');
  return TextEditingValue(
    text: marked.replaceAll('|', ''),
    selection: TextSelection(baseOffset: start, extentOffset: end == start ? start : end - 1),
  );
}

String _write(TextEditingValue value) {
  final TextEditingValue(:text, :selection) = value;
  if (selection.isCollapsed) return text.replaceRange(selection.start, selection.start, '|');
  return '${selection.textBefore(text)}|${selection.textInside(text)}|${selection.textAfter(text)}';
}

void main() {
  test('bold goes on and off', () {
    for (final (before, after) in [
      ('a |big| b', 'a **|big|** b'),
      ('a **|big|** b', 'a |big| b'),
      ('a |big |b', 'a **|big|** b'),
      ('a bi|g b', 'a **|big|** b'),
      ('a |', 'a **|**'),
      ('a **|**', 'a |'),
      ('_|big|_', '_**|big|**_'),
      ('**_|big|_**', '_|big|_'),
      ('a |**big**| b', 'a |big| b'),
      ('|_**big**_|', '_|big|_'),
      ('|**a** or **b**|', '**|**a** or **b**|**'),
      ('|- one\n\ntwo|', '|- **one**\n\n**two**|'),
      ('|- **one**\n\n**two**|', '|- one\n\ntwo|'),
      ('|**one**\ntwo|', '|**one**\n**two**|'),
    ]) {
      expect(_write(toggleMark(_read(before), boldMark)), after, reason: before);
    }
  });

  test('lines become a list and plain again', () {
    String toggle(String text, {bool isNumbered = false}) =>
        _write(toggleList(_read(text), isNumbered: isNumbered));
    expect(toggle('a\nb|'), 'a\n- b|');
    expect(toggle('|a\nb|'), '|- a\n- b|');
    expect(toggle('|- a\n- b|'), '|a\nb|');
    expect(toggle('|- a\n- b|', isNumbered: true), '|1. a\n2. b|');
    expect(toggle('|', isNumbered: true), '1. |');
  });

  test('Enter goes on with a list, and ends it on an empty item', () {
    String enter(String text) {
      final before = _read(text);
      final cursor = before.selection.start;
      final after = TextEditingValue(
        text: before.text.replaceRange(cursor, cursor, '\n'),
        selection: TextSelection.collapsed(offset: cursor + 1),
      );
      return _write(ListContinuer().formatEditUpdate(before, after));
    }

    expect(enter('- a|'), '- a\n- |');
    expect(enter('9. a|'), '9. a\n10. |');
    expect(enter('- a\n- |'), '- a\n|');
    expect(enter('a|'), 'a\n|');
  });

  test('a link never breaks out of its marks', () {
    final link = insertLink(
      _read('See |x| now'),
      words: 'a [map]',
      address: Uri.parse('https://a.example/(x'),
    );
    expect(_write(link), 'See [a  map](https://a.example/%28x)| now');
    expect(withoutMarks(link.text), 'See a  map now');
  });

  testWidgets('the buttons format what is written, and the details show it', (tester) async {
    await openDemo(tester, phoneSize);
    await tapOn(tester, find.text('Call Grandma'));
    await tapOn(tester, find.byTooltip('Edit'));
    final field = find.widgetWithText(TextField, 'Video call: https://meet.example.com/grandma');
    expect(find.byTooltip('Bold'), findsNothing);

    await tapOn(tester, field);
    await tester.enterText(field, 'Ask');
    await tapOn(tester, find.byTooltip('Bold'));
    final written = find.widgetWithText(TextField, '**Ask**');
    expect(written, findsOneWidget);

    tester.widget<TextField>(written).controller!.selection = const TextSelection.collapsed(
      offset: 7,
    );
    await tapOn(tester, find.byTooltip('Link'));
    await tester.enterText(find.widgetWithText(TextField, 'Words to show'), 'recipe');
    await tapOn(tester, find.text('Add'));
    expect(find.text('This is not a web address'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Web address'), 'cake.example');
    await tapOn(tester, find.text('Add'));
    await tapOn(tester, find.text('Save'));

    await tapOn(tester, find.text('Call Grandma'));
    expect(find.text('Askrecipe', findRichText: true), findsOneWidget);
    await tester.tapOnText(find.textRange.ofSubstring('recipe'));
    await tester.pumpAndSettle();
    expect(find.text('cake.example'), findsOneWidget);
  });
}
