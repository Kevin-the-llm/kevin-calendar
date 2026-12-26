// Kevin's help, on both sizes. The demo has answers of its own.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/fake_calendar_api.dart';
import 'package:kevincalendar/data/kevin.dart';
import 'package:kevincalendar/ui/ask_kevin.dart';
import 'package:kevincalendar/ui/editor_rows.dart';
import 'package:kevincalendar/ui/event_details.dart';
import 'package:kevincalendar/ui/event_editor.dart';
import 'package:kevincalendar/ui/kevin_help.dart';
import 'package:kevincalendar/ui/memory_switch.dart';
import 'package:kevincalendar/ui/quick_create.dart';
import 'package:material_ui/material_ui.dart';

import 'app_for_tests.dart';

const _sentence = "Dinner with Sam at Luigi's Friday 7pm";

Finder _inKevin(Finder finder) => find.descendant(of: find.byType(AskKevin), matching: finder);

/// Opens an empty event on a phone, and lets Kevin read [sentence].
Future<void> _fillIn(WidgetTester tester, String sentence) async {
  await tapOn(tester, find.byTooltip('Create event'));
  await tester.enterText(find.widgetWithText(TextField, 'Title'), sentence);
  await tapOn(tester, find.text('Let Kevin fill this in'));
}

void main() {
  testWidgets('a phone asks Kevin, and opens an event that he used', (tester) async {
    await openDemo(tester, phoneSize);
    await tapOn(tester, find.byTooltip('Ask Kevin'));

    await tapOn(tester, find.text('Sum up my day'));

    expect(find.textContaining('Call Grandma, today at 11:00 am'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Sum up my day'), findsNothing);
    expect(find.widgetWithText(OutlinedButton, 'Sum up my week'), findsOneWidget);
    await tapOn(tester, _inKevin(find.widgetWithText(OutlinedButton, 'Walk')));
    expect(find.byType(EventDetails), findsOneWidget);
  });

  testWidgets('a computer shows the times of what Kevin looked at', (tester) async {
    await openDemo(tester, computerSize);
    await tapOn(tester, find.text('Ask Kevin'));
    await tester.enterText(_inKevin(find.byType(TextField)), 'Sum up my day');
    await tapOn(tester, find.byTooltip('Ask'));

    await tapOn(tester, _inKevin(find.textContaining('2:00 pm').last));
    expect(find.byType(EventDetails), findsOneWidget);
    await tapOn(tester, find.byTooltip('Close'));

    await tapOn(tester, find.byTooltip('Close Ask Kevin'));
    expect(find.byType(AskKevin), findsNothing);
  });

  testWidgets('more events than fit are behind a button', (tester) async {
    await openDemo(tester, phoneSize);
    await tapOn(tester, find.byTooltip('Ask Kevin'));
    await tapOn(tester, find.text('Sum up my week'));

    await tapOn(tester, _inKevin(find.textContaining(RegExp(r'^\d+ more$'))));

    expect(_inKevin(find.textContaining(RegExp(r'^\d+ more$'))), findsNothing);
    expect(_inKevin(find.widgetWithText(OutlinedButton, 'Dinner with Sam')), findsOneWidget);
  });

  testWidgets('Kevin fills in an event, and the person saves it', (tester) async {
    await openDemo(tester, phoneSize);
    await _fillIn(tester, _sentence);

    expect(find.text('You typed: $_sentence'), findsOneWidget);
    expect(find.text("Luigi's"), findsOneWidget);
    expect(find.text('Kevin guessed the end'), findsOneWidget);
    expect(find.byType(GuessOutline), findsOneWidget);
    expect(find.text('Let Kevin fill this in'), findsNothing);

    await tapOn(tester, find.text('Save'));
    expect(find.byType(EventEditor), findsNothing);
  });

  testWidgets('a guess that the person changes is no guess any more', (tester) async {
    await openDemo(tester, phoneSize);
    await _fillIn(tester, _sentence);

    await tapOn(tester, find.text('8:00 pm'));
    await tapOn(tester, find.text('OK'));

    expect(find.text('Kevin guessed the end'), findsNothing);
    expect(find.byType(GuessOutline), findsNothing);
  });

  testWidgets('q opens the box for a sentence', (tester) async {
    await openDemo(tester, computerSize);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyQ);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(of: find.byType(QuickCreate), matching: find.byType(TextField)),
      _sentence,
    );

    await tapOn(tester, find.text('Let Kevin fill this in'));

    expect(find.byType(QuickCreate), findsNothing);
    expect(find.byType(KevinNote), findsOneWidget);
  });

  testWidgets('Kevin needs words to read', (tester) async {
    await openDemo(tester, phoneSize);
    await _fillIn(tester, ' ');

    expect(find.textContaining('First type what it is'), findsOneWidget);
    expect(find.byType(KevinNote), findsNothing);
  });

  testWidgets('with Kevin off nothing offers him', (tester) async {
    await openDemo(tester, phoneSize);
    await openSettings(tester);
    await tapOn(tester, find.text('Kevin'));
    await tapOn(tester, find.byTooltip('Back'));

    expect(find.byTooltip('Ask Kevin'), findsNothing);
    await tapOn(tester, find.byTooltip('Create event'));
    expect(find.text('Let Kevin fill this in'), findsNothing);
  });

  testWidgets("Kevin's memory is off until the person turns it on", (tester) async {
    await openDemo(tester, phoneSize);
    await openSettings(tester);
    final memorySwitch = find.widgetWithText(EditorSwitch, "Kevin's memory");
    expect(tester.widget<EditorSwitch>(memorySwitch).value, isFalse);

    await tapOn(tester, memorySwitch);
    expect(tester.widget<EditorSwitch>(memorySwitch).value, isTrue);

    await tapOn(tester, find.byTooltip('Back'));
    await openSettings(tester);
    expect(tester.widget<EditorSwitch>(memorySwitch).value, isTrue);

    await tapOn(tester, find.widgetWithText(EditorSwitch, 'Kevin'));
    expect(memorySwitch, findsNothing);
  });

  testWidgets('a server without an inbox shows no switch', (tester) async {
    await tester.pumpWidget(MaterialApp(home: MemorySwitch(api: _ApiWithoutInbox())));
    await tester.pumpAndSettle();

    expect(find.byType(EditorSwitch), findsNothing);
  });
}

class _ApiWithoutInbox extends FakeCalendarApi {
  @override
  Future<KevinMemory> kevinMemory() async => const KevinMemory(isAvailable: false, isOn: false);
}
