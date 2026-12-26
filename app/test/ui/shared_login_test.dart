import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:kevin_shared_login/kevin_shared_login.dart';
import 'package:kevincalendar/data/home_http.dart';
import 'package:kevincalendar/ui/calendar_screen.dart';
import 'package:kevincalendar/ui/sign_in.dart';

import '../data/other_apps.dart';
import '../data/scripted_http.dart';
import 'app_for_tests.dart';

/// Home as it answers a borrowed login. It then goes away, which is enough to
/// show an empty calendar.
ScriptedHttp _homeThatLetsIn() {
  final http = ScriptedHttp()
    ..answer(200, '{"calendar": "https://calendar.example.com"}')
    ..answer(200, '{"email": "alex@example.com"}')
    ..answer(200, '{"user": {"id": "alex", "name": "Alex"}, "household": []}');
  for (var call = 0; call < 50; call++) {
    http.fail(const NotHome());
  }
  return http;
}

/// Opens the app as a phone does: it is on the screen a moment after it started.
Future<void> _openOnPhone(
  WidgetTester tester,
  FakeOtherApps otherApps, {
  ScriptedHttp? http,
}) async {
  await openApp(tester, phoneSize, http: http, sharedLogin: otherApps);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await tester.pump();
  await tester.pump();
}

void main() {
  late FakeOtherApps otherApps;

  setUp(() => otherApps = FakeOtherApps());

  testWidgets('opens signed in when another Kevin app has a login', (tester) async {
    otherApps.answer = BorrowAnswer.lent(lentLogin());
    await _openOnPhone(tester, otherApps, http: _homeThatLetsIn());

    expect(find.byType(CalendarScreen), findsOneWidget);
    expect(find.byType(SignInScreen), findsNothing);

    // Another app tells this one to sign out. It must not borrow again.
    await otherApps.lender.signOut();
    await tester.pumpAndSettle();
    expect(find.byType(SignInScreen), findsOneWidget);
    expect(otherApps.refusedTokens, hasLength(1));
  });

  testWidgets('asks to sign in when no other app has a login', (tester) async {
    await _openOnPhone(tester, otherApps);
    await tester.pumpAndSettle();

    expect(find.byType(SignInScreen), findsOneWidget);
  });

  testWidgets('says why the login of another app can not be used', (tester) async {
    otherApps.answer = const BorrowAnswer.notHome();
    await _openOnPhone(tester, otherApps);
    await tester.pumpAndSettle();

    expect(find.textContaining('signed in to another Kevin app'), findsOneWidget);
  });

  testWidgets('the demo neither lends nor signs out the other apps', (tester) async {
    await _openOnPhone(tester, otherApps);
    await tapOn(tester, find.textContaining('Try the demo'));

    expect((await otherApps.lender.lend(null)).status, BorrowStatus.signedOut);
    await openSettings(tester);
    await tapOn(tester, find.text('Sign out'));

    expect(find.byType(SignInScreen), findsOneWidget);
    expect(otherApps.areSignedOut, isFalse);
  });
}
