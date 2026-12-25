// Sending the app's log, from the settings and after a crash.
import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/app_log.dart';
import 'package:kevincalendar/data/calendar_data.dart';
import 'package:kevincalendar/data/fake_calendar_api.dart';
import 'package:kevincalendar/ui/debug_log.dart';
import 'package:kevincalendar/ui/look.dart';
import 'package:material_ui/material_ui.dart';

import 'app_for_tests.dart';

/// Shows a button that asks about a crash, like the app does at its start.
Future<void> _openAfterCrash(WidgetTester tester) async {
  await AppLog.instance.addCrash('android', 'not responding', const []);
  addTearDown(AppLog.instance.forgetCrash);
  final data = CalendarData(FakeCalendarApi(), onSignInNeeded: () {});
  addTearDown(data.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: calendarTheme(Brightness.light),
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => offerCrashReport(context, data),
          child: const Text('Start'),
        ),
      ),
    ),
  );
  await tapOn(tester, find.text('Start'));
}

void main() {
  testWidgets('a person reads the log, sends it, and sees what Kevin says', (tester) async {
    await _openAfterCrash(tester);
    await tapOn(tester, find.text('Look it over'));

    await tapOn(tester, find.textContaining('Show what will be sent'));
    expect(find.textContaining('crash where=android kind=not responding'), findsOneWidget);
    await tapOn(tester, find.text('Send'));

    expect(find.text('Kevin says'), findsOneWidget);
    expect(find.textContaining('dr_demo'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('the app asks about a crash once', (tester) async {
    await _openAfterCrash(tester);
    await tapOn(tester, find.text('Not now'));
    await tapOn(tester, find.text('Start'));

    expect(find.text('Look it over'), findsNothing);
    expect(find.byType(DebugLogScreen), findsNothing);
  });
}
