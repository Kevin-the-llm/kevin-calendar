// The app for someone who uses large text, only a keyboard, or a screen reader.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/ui/ask_kevin.dart';
import 'package:kevincalendar/ui/event_details.dart';
import 'package:kevincalendar/ui/time_drag.dart';
import 'package:kevincalendar/ui/time_grid.dart';
import 'package:material_ui/material_ui.dart';

import 'app_for_tests.dart';

/// Uses [brightness] and text of twice its size for one test.
void _useLargeText(WidgetTester tester, Brightness brightness) {
  tester.platformDispatcher.textScaleFactorTestValue = 2;
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  addTearDown(tester.platformDispatcher.clearAllTestValues);
}

/// Checks that nothing is cut off, all words can be read, and every button says
/// what it does.
Future<void> _checkScreen(WidgetTester tester) async {
  expect(tester.takeException(), isNull);
  await expectLater(tester, meetsGuideline(textContrastGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
}

int _dayCount(WidgetTester tester) => tester.widget<TimeGrid>(find.byType(TimeGrid)).days.length;

String? _focusedWords() {
  final focused = FocusManager.instance.primaryFocus!.context!;
  return focused.findAncestorWidgetOfExactType<Semantics>()?.properties.label;
}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('a phone with large text can be read, ${brightness.name}', (tester) async {
      _useLargeText(tester, brightness);
      final semantics = tester.ensureSemantics();
      await openDemo(tester, phoneSize);
      await _checkScreen(tester);
      for (final view in ['Day', '3 days', 'Week', 'Month', 'Schedule']) {
        await pickViewOnPhone(tester, view);
        await _checkScreen(tester);
      }

      await tapOn(tester, find.byTooltip('Ask Kevin'));
      await tapOn(tester, find.text('Sum up my day'));
      await _checkScreen(tester);
      await tapOn(tester, find.byTooltip('Close Ask Kevin'));

      await tapOn(tester, find.text('Call Grandma').first);
      await _checkScreen(tester);
      await tapOn(tester, find.byTooltip('Close'));

      await tapOn(tester, find.byTooltip('Create event'));
      await _checkScreen(tester);
      semantics.dispose();
    });

    testWidgets('a computer with large text can be read, ${brightness.name}', (tester) async {
      _useLargeText(tester, brightness);
      final semantics = tester.ensureSemantics();
      await openDemo(tester, computerSize);
      for (final view in ['Day', '4 days', 'Month', 'Year', 'Schedule', 'Week']) {
        await pickViewOnComputer(tester, view);
        await _checkScreen(tester);
      }
      semantics.dispose();
    });
  }

  testWidgets('large text makes a week a few days, and steps by them', (tester) async {
    await openDemo(tester, phoneSize);
    await pickViewOnPhone(tester, 'Week');
    expect(_dayCount(tester), 7);

    _useLargeText(tester, Brightness.light);
    await tester.pumpAndSettle();

    expect(_dayCount(tester), 3);
    final firstDay = tester.widget<TimeGrid>(find.byType(TimeGrid)).days.first;
    await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
    await tester.pumpAndSettle();
    final nextFirstDay = tester.widget<TimeGrid>(find.byType(TimeGrid)).days.first;
    expect(nextFirstDay.difference(firstDay).inDays, 3);
  });

  testWidgets('arrows walk over the events, and Enter opens one', (tester) async {
    await openDemo(tester, computerSize);
    await pickViewOnComputer(tester, 'Day');

    final walked = <String?>[];
    for (var press = 0; press < 3; press++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      walked.add(_focusedWords());
    }
    expect(walked, containsAllInOrder([startsWith('Call Grandma'), startsWith('Walk')]));

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(EventDetails), findsOneWidget);
  });

  testWidgets('arrows start at an event that is not scrolled away', (tester) async {
    // Low, or the evening ends before the morning is out of sight.
    await openDemo(tester, const Size(1440, 700));
    await pickViewOnComputer(tester, 'Day');
    // The task without a time would be the first one.
    await tapOn(tester, find.text('Tasks'));
    // From 7 am to noon, so Call Grandma at 11 am is behind the name of the day.
    await tester.drag(find.byType(TimeGrid), const Offset(0, -5 * hourHeight));
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();

    expect(_focusedWords(), startsWith('Walk'));
  });

  testWidgets('arrows stay in a text field', (tester) async {
    await openDemo(tester, computerSize);
    await tapOn(tester, find.text('Ask Kevin'));
    await tapOn(
      tester,
      find.descendant(of: find.byType(AskKevin), matching: find.byType(TextField)),
    );
    final focused = FocusManager.instance.primaryFocus;

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();

    expect(FocusManager.instance.primaryFocus, focused);
  });

  testWidgets('an event moves without dragging', (tester) async {
    await openDemo(tester, computerSize);
    await pickViewOnComputer(tester, 'Day');
    await tapOn(tester, find.text('Walk'));
    await tapOn(tester, find.byTooltip('More'));
    await tapOn(tester, find.text('Move…'));
    await tapOn(tester, find.text('OK'));
    await tapOn(tester, find.text('AM'));
    await tapOn(tester, find.text('OK'));

    expect(find.bySemanticsLabel(RegExp('^Walk, .*2:00 to 3:30 am')), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);
  });

  testWidgets('an end before the start is on the next day', (tester) async {
    await openDemo(tester, computerSize);
    await pickViewOnComputer(tester, 'Day');
    await tapOn(tester, find.text('Walk'));
    await tapOn(tester, find.byTooltip('More'));
    await tapOn(tester, find.text('Change length…'));
    await tapOn(tester, find.text('AM'));
    await tapOn(tester, find.text('OK'));

    expect(find.bySemanticsLabel(RegExp('^Walk, .*2:00 pm to .*3:30 am')), findsOneWidget);

    await tapOn(tester, find.text('Walk'));
    await tapOn(tester, find.byTooltip('More'));
    await tapOn(tester, find.text('Change length…'));
    await tapOn(tester, find.text('PM'));
    await tapOn(tester, find.text('OK'));

    expect(find.bySemanticsLabel(RegExp('^Walk, .*2:00 to 3:30 pm')), findsOneWidget);
  });
}
