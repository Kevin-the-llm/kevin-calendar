import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/secret_store.dart';
import 'package:kevincalendar/platform/home.dart';
import 'package:kevincalendar/ui/app.dart';
import 'package:kevincalendar/ui/dates.dart';
import 'package:kevincalendar/ui/sign_in.dart';
import 'package:material_ui/material_ui.dart';

import '../data/scripted_http.dart';

const _phoneSize = Size(412, 915);
const _computerSize = Size(1440, 900);

Future<void> _openApp(WidgetTester tester, Size size, {ScriptedHttp? http}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final home = Home(http: http ?? ScriptedHttp(), store: MemorySecretStore());
  await tester.pumpWidget(KevinCalendarApp(home: home, isSignedIn: false));
}

Future<void> _startDemo(WidgetTester tester) async {
  await tester.tap(find.textContaining('Try the demo'));
  await tester.pumpAndSettle();
}

/// Opens the settings, which are in the drawer on a phone.
Future<void> _openSettings(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Menu'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Settings'));
  await tester.pumpAndSettle();
}

Brightness _brightness(WidgetTester tester) =>
    Theme.of(tester.element(find.byType(Scaffold).last)).brightness;

void main() {
  testWidgets('sign-in asks for what is missing', (tester) async {
    await _openApp(tester, _phoneSize);

    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pump();

    expect(find.textContaining("Type Kevin's address"), findsOneWidget);
  });

  testWidgets('a server without a calendar says so', (tester) async {
    final http = ScriptedHttp()..answer(200, '{}');
    await _openApp(tester, _phoneSize, http: http);

    await tester.enterText(find.byType(TextField).at(0), 'kevin.example.com');
    await tester.enterText(find.byType(TextField).at(1), 'alex@example.com');
    await tester.enterText(find.byType(TextField).at(2), 'secret');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();

    expect(find.text('This Kevin server lists no calendar service.'), findsOneWidget);
    expect(http.sentPaths, ['/.well-known/kevin']);
  });

  testWidgets('the demo opens the week on a computer', (tester) async {
    await _openApp(tester, _computerSize);
    await _startDemo(tester);

    expect(find.text(appTitle), findsOneWidget);
    expect(find.text('Call Grandma'), findsOneWidget);
    expect(find.text('Secure, on your home network'), findsOneWidget);
  });

  testWidgets('the demo opens today on a phone', (tester) async {
    await _openApp(tester, _phoneSize);
    await _startDemo(tester);

    expect(find.text(monthName(DateTime.now())), findsOneWidget);
    expect(find.text('Call Grandma'), findsOneWidget);
    expect(find.text('Secure, on your home network'), findsNothing);

    await tester.tap(find.byTooltip('Menu'));
    await tester.pumpAndSettle();

    expect(find.text('Secure, on your home network'), findsOneWidget);
  });

  testWidgets('choosing the dark theme changes the app', (tester) async {
    await _openApp(tester, _phoneSize);
    await _startDemo(tester);
    await _openSettings(tester);
    expect(_brightness(tester), Brightness.light);

    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();

    expect(_brightness(tester), Brightness.dark);
  });

  testWidgets('signing out goes back to sign-in', (tester) async {
    await _openApp(tester, _phoneSize);
    await _startDemo(tester);
    await _openSettings(tester);

    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();

    expect(find.byType(SignInScreen), findsOneWidget);
  });

  testWidgets('large text fits on a small phone', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await _openApp(tester, const Size(360, 640));
    await tester.ensureVisible(find.textContaining('Try the demo'));
    await _startDemo(tester);

    expect(tester.takeException(), isNull);
  });
}
