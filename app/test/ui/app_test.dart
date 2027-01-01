import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/home_http.dart';
import 'package:kevincalendar/ui/app.dart';
import 'package:kevincalendar/ui/dates.dart';
import 'package:kevincalendar/ui/sign_in.dart';
import 'package:material_ui/material_ui.dart';

import '../data/scripted_http.dart';
import 'app_for_tests.dart';

Brightness _brightness(WidgetTester tester) =>
    Theme.of(tester.element(find.byType(Scaffold).last)).brightness;

void main() {
  testWidgets('sign-in asks for what is missing', (tester) async {
    await openApp(tester, phoneSize);

    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pump();

    expect(find.textContaining("Type Kevin's address"), findsOneWidget);
  });

  testWidgets('a server without a calendar says so', (tester) async {
    final http = ScriptedHttp()..answer(200, '{}');
    await openApp(tester, phoneSize, http: http);

    await tester.enterText(find.byType(TextField).at(0), 'kevin.example.com');
    await tester.enterText(find.byType(TextField).at(1), 'alex@example.com');
    await tester.enterText(find.byType(TextField).at(2), 'secret');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();

    expect(find.text('This Kevin server lists no calendar service.'), findsOneWidget);
    expect(http.sentPaths, ['/.well-known/kevin']);
  });

  testWidgets('an iPhone says what it needs to reach home', (tester) async {
    final http = ScriptedHttp()..fail(const NotHome());
    await openApp(tester, phoneSize, http: http);
    // iOS itself trusts what the person installed.
    expect(find.text('Trust certificates installed on this phone'), findsNothing);

    await tester.enterText(find.byType(TextField).at(0), 'kevin.example.com');
    await tester.enterText(find.byType(TextField).at(1), 'alex@example.com');
    await tester.enterText(find.byType(TextField).at(2), 'secret');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();

    expect(find.textContaining('"Local Network"'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('the demo opens the week on a computer', (tester) async {
    await openDemo(tester, computerSize);

    expect(find.text(appTitle), findsOneWidget);
    expect(find.text('Call Grandma'), findsOneWidget);
    expect(find.text('Secure, on your home network'), findsOneWidget);
  });

  testWidgets('the demo opens the schedule on a phone', (tester) async {
    await openDemo(tester, phoneSize);

    expect(find.text(monthName(testNow())), findsOneWidget);
    expect(find.text('Call Grandma'), findsOneWidget);
    expect(find.text('Secure, on your home network'), findsNothing);

    await tester.tap(find.byTooltip('Menu'));
    await tester.pumpAndSettle();

    expect(find.text('Secure, on your home network'), findsOneWidget);
  });

  testWidgets('choosing the dark theme changes the app', (tester) async {
    await openDemo(tester, phoneSize);
    await openSettings(tester);
    expect(_brightness(tester), Brightness.light);

    await tapOn(tester, find.text('Dark'));

    expect(_brightness(tester), Brightness.dark);
  });

  testWidgets('signing out goes back to sign-in', (tester) async {
    await openDemo(tester, phoneSize);
    await openSettings(tester);

    await tapOn(tester, find.text('Sign out'));

    expect(find.byType(SignInScreen), findsOneWidget);
  });

  testWidgets('large text fits on a small phone', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await openDemo(tester, const Size(360, 640));

    expect(tester.takeException(), isNull);
  });
}
