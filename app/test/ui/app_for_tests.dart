// The whole app in a test, on a phone or a computer.
import 'package:flutter_test/flutter_test.dart';
import 'package:kevin_shared_login/kevin_shared_login.dart';
import 'package:kevincalendar/data/secret_store.dart';
import 'package:kevincalendar/platform/home.dart';
import 'package:kevincalendar/ui/app.dart';
import 'package:material_ui/material_ui.dart';

import '../data/scripted_http.dart';

const phoneSize = Size(412, 915);
const computerSize = Size(1440, 900);

/// The time for the whole app in a test. It stands still, and it is not on the
/// half hour: a new event then starts in 30 minutes, so its reminder would ring.
DateTime testNow() => DateTime(2026, 12, 25, 12, 10);

/// Opens the app on its sign-in screen.
Future<void> openApp(
  WidgetTester tester,
  Size size, {
  ScriptedHttp? http,
  SharedLogin? sharedLogin,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final home = Home(
    http: http ?? ScriptedHttp(),
    store: MemorySecretStore(),
    sharedLogin: sharedLogin,
  );
  await tester.pumpWidget(KevinCalendarApp(home: home, isSignedIn: false, now: testNow));
}

/// Opens the app and starts the demo.
Future<void> openDemo(WidgetTester tester, Size size) async {
  await openApp(tester, size);
  await tapOn(tester, find.textContaining('Try the demo'));
}

/// Taps something, and waits until the screen is still again.
Future<void> tapOn(WidgetTester tester, Finder finder) async {
  await tester.pumpAndSettle();
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// Opens the settings, which are in the drawer on a phone.
Future<void> openSettings(WidgetTester tester) async {
  await tapOn(tester, find.byTooltip('Menu'));
  await tapOn(tester, find.text('Settings'));
}

/// Picks a view in the drawer of a phone.
Future<void> pickViewOnPhone(WidgetTester tester, String view) async {
  await tapOn(tester, find.byTooltip('Menu'));
  await tapOn(tester, find.widgetWithText(ListTile, view));
}

/// Picks a view in the menu of the top bar.
Future<void> pickViewOnComputer(WidgetTester tester, String view) async {
  await tapOn(tester, find.byIcon(Icons.keyboard_arrow_down));
  await tapOn(tester, find.widgetWithText(MenuItemButton, view));
}
