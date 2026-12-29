import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/calendar_data.dart';
import 'package:kevincalendar/platform/google_access.dart';
import 'package:kevincalendar/ui/google_import_screen.dart';
import 'package:kevincalendar/ui/look.dart';
import 'package:kevincalendar/ui/settings_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../data/recording_api.dart';
import 'app_for_tests.dart';

/// Fails, or says that the person said no.
class _NoAccess implements GoogleAccess {
  _NoAccess({required this.fails});

  bool fails;

  @override
  bool get isOffered => true;

  @override
  Future<String?> askForCode(String clientId, {bool alwaysAsks = false}) async {
    if (fails) throw const GoogleAccessFailed();
    return null;
  }
}

/// Shows a button that opens the import with this access.
Future<void> _openWith(WidgetTester tester, GoogleAccess access) async {
  final data = CalendarData(RecordingApi(), onSignInNeeded: () {}, now: christmasNoon)
    ..googleClientId = 'client';
  addTearDown(data.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: calendarTheme(Brightness.light),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => GoogleImportView(data: data, access: access),
              ),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  );
  await tapOn(tester, find.text('Open'));
}

void main() {
  for (final (name, size) in [('phone', phoneSize), ('computer', computerSize)]) {
    testWidgets('one tap brings in every calendar on a $name', (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await openDemo(tester, size);
      if (size == phoneSize) {
        await openSettings(tester);
      } else {
        await tapOn(tester, find.byTooltip('Settings'));
      }
      await tapOn(tester, find.text('Import from Google'));
      expect(find.text('2 added.'), findsOneWidget);
      await tapOn(tester, find.text('Done'));
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(find.text('Football'), findsOneWidget);
      expect(find.text('Book club'), findsOneWidget);

      await tapOn(tester, find.text('Import from Google'));
      expect(find.text('2 were already there.'), findsOneWidget);
    });
  }

  testWidgets('a home without its own client at Google offers no import', (tester) async {
    final api = RecordingApi()..googleClientId = null;
    final data = CalendarData(api, onSignInNeeded: () {}, now: christmasNoon);
    addTearDown(data.dispose);
    await data.start();
    await tester.pumpWidget(
      MaterialApp(
        theme: calendarTheme(Brightness.light),
        home: SettingsScreen(data: data, onSignOut: () {}),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Import a file'), findsOneWidget);
    expect(find.text('Import from Google'), findsNothing);
  });

  testWidgets('someone who says no at Google is back where they were', (tester) async {
    await _openWith(tester, _NoAccess(fails: false));
    expect(find.byType(GoogleImportView), findsNothing);
  });

  testWidgets('a sign-in that fails says so, and can be tried again', (tester) async {
    final access = _NoAccess(fails: true);
    await _openWith(tester, access);
    expect(find.text(googleAccessFailedWords), findsOneWidget);
    access.fails = false;
    await tapOn(tester, find.text('Try again'));
    expect(find.byType(GoogleImportView), findsNothing);
  });
}
