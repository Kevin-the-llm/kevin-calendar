import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/ui/event_editor.dart';
import 'package:kevincalendar/ui/time_grid.dart';
import 'package:kevincalendar/ui/title_suggestions.dart';
import 'package:material_ui/material_ui.dart';

import 'app_for_tests.dart';

Finder _suggestion(String title) => find.descendant(
  of: find.byType(TitleSuggestions),
  matching: find.widgetWithText(InkWell, title),
);

String _typedTitle(WidgetTester tester) => tester
    .widget<TextField>(
      find.descendant(of: find.byType(TitleSuggestions), matching: find.byType(TextField)),
    )
    .controller!
    .text;

void main() {
  testWidgets('a past title fills in the new one', (tester) async {
    await openDemo(tester, phoneSize);
    await tapOn(tester, find.byTooltip('Create event'));
    await tester.enterText(find.widgetWithText(TextField, 'Title'), 'pla');
    await tapOn(tester, _suggestion('Planning review'));

    expect(_typedTitle(tester), 'Planning review');
    expect(_suggestion('Planning review'), findsNothing);
  });

  testWidgets('the box on the grid suggests too, for a mouse', (tester) async {
    await openDemo(tester, computerSize);
    await tester.tapAt(tester.getRect(find.byType(TimeGrid)).center);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Add a title'), 'foot');
    await tester.pumpAndSettle();
    await tester.tap(_suggestion('Football'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();

    expect(_typedTitle(tester), 'Football');
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('a task has no suggestions, because they come from events', (tester) async {
    await openDemo(tester, computerSize);
    await tester.tapAt(tester.getRect(find.byType(TimeGrid)).center);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Add a title'), 'foot');
    await tapOn(tester, find.text('Task'));

    expect(_suggestion('Football'), findsNothing);
  });

  testWidgets('Enter saves what was typed, not a suggestion', (tester) async {
    await openDemo(tester, computerSize);
    await tester.tapAt(tester.getRect(find.byType(TimeGrid)).center);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Add a title'), 'foot');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(find.text('foot'), findsOneWidget);
  });

  testWidgets('an event that is only opened has no suggestions', (tester) async {
    await openDemo(tester, phoneSize);
    await tapOn(tester, find.text('Call Grandma'));
    await tapOn(tester, find.byTooltip('Edit'));

    expect(find.byType(EventEditor), findsOneWidget);
    expect(find.byIcon(Icons.history), findsNothing);
  });
}
