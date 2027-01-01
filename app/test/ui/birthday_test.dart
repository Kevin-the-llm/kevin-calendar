import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/ui/birthday_editor.dart';
import 'package:kevincalendar/ui/time_grid.dart';
import 'package:material_ui/material_ui.dart';

import 'app_for_tests.dart';

const _title = "Mia's birthday";

/// Makes a birthday today, with the create button of a phone.
Future<void> _makeBirthday(WidgetTester tester, {String? year}) async {
  await tapOn(tester, find.byTooltip('Create event'));
  await tester.enterText(find.widgetWithText(TextField, 'Title'), _title);
  await tapOn(tester, find.text('Birthday'));
  expect(find.text('25 December, every year'), findsOneWidget);
  if (year != null) await _typeYear(tester, 'Add the year of birth', year);
  await tapOn(tester, find.text('Save'));
}

Future<void> _typeYear(WidgetTester tester, String row, String year) async {
  await tapOn(tester, find.text(row));
  final question = find.byType(AlertDialog);
  await tester.enterText(find.descendant(of: question, matching: find.byType(TextField)), year);
  await tapOn(tester, find.text('Set'));
}

void main() {
  testWidgets('a birthday shows the age', (tester) async {
    await openDemo(tester, phoneSize);
    await _makeBirthday(tester, year: '1990');

    expect(find.byType(BirthdayEditor), findsNothing);
    expect(find.byIcon(Icons.cake_outlined), findsOneWidget);
    await tapOn(tester, find.text(_title));
    expect(find.text('Born in 1990, turns 36'), findsOneWidget);
    expect(find.byTooltip('More'), findsNothing);
  });

  testWidgets('a change to a birthday asks nothing about the other years', (tester) async {
    await openDemo(tester, phoneSize);
    await _makeBirthday(tester);
    await tapOn(tester, find.text(_title));
    expect(find.text('Birthday, every year'), findsOneWidget);

    await tapOn(tester, find.byTooltip('Edit'));
    await _typeYear(tester, 'Add the year of birth', '2000');
    await tapOn(tester, find.text('Save'));

    await tapOn(tester, find.text(_title));
    expect(find.text('Born in 2000, turns 26'), findsOneWidget);
  });

  testWidgets('a birthday is deleted as a whole, and comes back', (tester) async {
    await openDemo(tester, phoneSize);
    await _makeBirthday(tester);
    await tapOn(tester, find.text(_title));
    await tapOn(tester, find.byTooltip('Delete'));

    expect(find.text('Birthday deleted'), findsOneWidget);
    expect(find.text(_title), findsNothing);
    await tapOn(tester, find.text('Undo'));
    expect(find.text(_title), findsOneWidget);
  });

  testWidgets('wrong years and missing names are refused', (tester) async {
    await openDemo(tester, phoneSize);
    await tapOn(tester, find.byTooltip('Create event'));
    await tapOn(tester, find.text('Birthday'));
    await tapOn(tester, find.text('Save'));
    expect(find.text('Say whose birthday it is.'), findsOneWidget);

    await _typeYear(tester, 'Add the year of birth', '2050');
    expect(find.text('Type a year from 1900 to 2026.'), findsOneWidget);
    expect(find.text('Add the year of birth'), findsOneWidget);
  });

  testWidgets('a click on the grid can make a birthday', (tester) async {
    await openDemo(tester, computerSize);
    await tester.tapAt(tester.getRect(find.byType(TimeGrid)).center);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), _title);
    await tapOn(tester, find.text('Birthday'));
    await tapOn(tester, find.text('Save'));

    expect(find.text(_title), findsOneWidget);
  });
}
