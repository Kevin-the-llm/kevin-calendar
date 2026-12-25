import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/ui/calendar_settings.dart';
import 'package:material_ui/material_ui.dart';

import 'app_for_tests.dart';

void main() {
  /// Makes a calendar from the side panel, and stays in its settings.
  Future<void> addGarden(WidgetTester tester) async {
    await openDemo(tester, computerSize);
    await tapOn(tester, find.text('Add calendar'));
    if (find.byType(TabBar).evaluate().isEmpty) await tapOn(tester, find.text('New calendar'));
    await tester.enterText(find.byType(TextField), 'Garden');
    await tapOn(tester, find.text('Add'));
    expect(find.byType(CalendarSettingsScreen), findsOneWidget);
  }

  testWidgets('a new calendar is in the side panel', (tester) async {
    await addGarden(tester);

    await tapOn(tester, find.byTooltip('Back'));

    expect(find.text('Garden'), findsOneWidget);
  });

  testWidgets('a calendar can get another name, colour and description', (tester) async {
    await addGarden(tester);

    await tapOn(tester, find.text('Name'));
    await tester.enterText(find.byType(TextField), 'Vegetables');
    await tapOn(tester, find.text('Save'));
    await tapOn(tester, find.text('Colour'));
    await tapOn(tester, find.byTooltip('Olive'));
    await tapOn(tester, find.text('Description'));
    await tester.enterText(find.byType(TextField), 'What to plant when');
    await tapOn(tester, find.text('Save'));

    // In the title and in the row.
    expect(find.text('Vegetables'), findsNWidgets(2));
    expect(find.text('What to plant when'), findsOneWidget);
  });

  testWidgets('a calendar is deleted after a question', (tester) async {
    await addGarden(tester);

    await tapOn(tester, find.text('Delete calendar'));
    await tapOn(tester, find.text('Keep it'));
    expect(find.byType(CalendarSettingsScreen), findsOneWidget);
    await tapOn(tester, find.text('Delete calendar'));
    await tapOn(tester, find.text('Delete'));

    expect(find.byType(CalendarSettingsScreen), findsNothing);
    expect(find.text('Garden'), findsNothing);
  });

  testWidgets('the settings list each calendar', (tester) async {
    await openDemo(tester, phoneSize);
    await openSettings(tester);

    await tapOn(tester, find.text('Family'));

    expect(find.byType(CalendarSettingsScreen), findsOneWidget);
  });
}
