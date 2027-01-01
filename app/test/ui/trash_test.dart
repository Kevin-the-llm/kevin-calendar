import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/ui/settings_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'app_for_tests.dart';

Future<void> _deleteOnComputer(WidgetTester tester, String title) async {
  await tapOn(tester, find.text(title));
  await tapOn(tester, find.widgetWithIcon(IconButton, Icons.delete_outline));
}

Future<void> _openTrash(WidgetTester tester) async {
  await tapOn(tester, find.byTooltip('Settings'));
  await tapOn(tester, find.text('Trash'));
}

Future<void> _leaveTrash(WidgetTester tester) async {
  await tapOn(tester, find.byTooltip('Back'));
  await tapOn(tester, find.byTooltip('Back'));
  expect(find.byType(SettingsScreen), findsNothing);
}

void main() {
  testWidgets('a deleted event comes back from the trash', (tester) async {
    await openDemo(tester, computerSize);
    await _deleteOnComputer(tester, 'Call Grandma');
    await _openTrash(tester);
    expect(find.text('Friday 25 December 2026, 11:00 to 11:45 am'), findsOneWidget);
    expect(find.text('Deleted 25 Dec 12:10 pm'), findsOneWidget);

    await tapOn(tester, find.byTooltip('Restore Call Grandma'));

    expect(find.textContaining('Nothing here'), findsOneWidget);
    await _leaveTrash(tester);
    expect(find.text('Call Grandma'), findsOneWidget);
  });

  testWidgets('something in the trash can be deleted forever', (tester) async {
    await openDemo(tester, computerSize);
    await _deleteOnComputer(tester, 'Call Grandma');
    await _openTrash(tester);

    await tapOn(tester, find.byTooltip('Delete Call Grandma forever'));
    await tapOn(tester, find.text('Keep it'));
    expect(find.text('Call Grandma'), findsOneWidget);
    await tapOn(tester, find.byTooltip('Delete Call Grandma forever'));
    await tapOn(tester, find.text('Delete forever'));

    expect(find.textContaining('Nothing here'), findsOneWidget);
    await _leaveTrash(tester);
    expect(find.text('Call Grandma'), findsNothing);
  });
}
