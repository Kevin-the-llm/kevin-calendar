// The keys of the calendar screen.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/ui/event_editor.dart';
import 'package:kevincalendar/ui/month_grid.dart';
import 'package:kevincalendar/ui/search_view.dart';
import 'package:kevincalendar/ui/settings_screen.dart';
import 'package:kevincalendar/ui/time_grid.dart';
import 'package:kevincalendar/ui/year_grid.dart';
import 'package:material_ui/material_ui.dart';

import 'app_for_tests.dart';

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

Future<void> _pressWithControl(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await _press(tester, key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
}

void main() {
  testWidgets('keys change the view and the days', (tester) async {
    await openDemo(tester, computerSize);

    await _press(tester, LogicalKeyboardKey.keyM);
    expect(find.byType(MonthGrid), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.keyY);
    expect(find.byType(YearGrid), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.keyD);
    expect(find.text('Call Grandma'), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.keyJ);
    expect(find.text('Call Grandma'), findsNothing);
    await _press(tester, LogicalKeyboardKey.keyT);
    expect(find.text('Call Grandma'), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.keyS);
    expect(find.byType(SettingsScreen), findsOneWidget);
  });

  testWidgets('an event can be made, deleted and brought back', (tester) async {
    await openDemo(tester, computerSize);

    await _press(tester, LogicalKeyboardKey.keyC);
    await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Call the bank');
    // While a person types, a letter is only a letter.
    await _press(tester, LogicalKeyboardKey.keyM);
    expect(find.byType(EventEditor), findsOneWidget);
    await _pressWithControl(tester, LogicalKeyboardKey.keyS);
    expect(find.byType(TimeGrid), findsOneWidget);

    await tapOn(tester, find.text('Call the bank').first);
    await _press(tester, LogicalKeyboardKey.delete);
    expect(find.text('Call the bank'), findsNothing);
    await _pressWithControl(tester, LogicalKeyboardKey.keyZ);
    expect(find.text('Call the bank'), findsAtLeastNWidgets(1));
  });

  testWidgets('a slash opens the search, and a question mark the list of keys', (tester) async {
    await openDemo(tester, computerSize);

    await _press(tester, LogicalKeyboardKey.slash);
    expect(find.byType(SearchView), findsOneWidget);
    await tapOn(tester, find.byTooltip('Close the search'));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await _press(tester, LogicalKeyboardKey.slash);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(find.text('Keyboard shortcuts'), findsOneWidget);
  });
}
