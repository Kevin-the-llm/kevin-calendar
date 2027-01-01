import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/platform/channel.dart';
import 'package:kevincalendar/platform/link_opener.dart';
import 'package:kevincalendar/ui/links.dart';
import 'package:kevincalendar/ui/look.dart';
import 'package:material_ui/material_ui.dart';

import 'app_for_tests.dart';

/// Answers for Android. Returns the calls that it got.
List<MethodCall> _answerForAndroid({required bool isOpened}) {
  final calls = <MethodCall>[];
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(platformChannel, (call) async {
    if (call.method != 'openWebsite' && call.method != 'openPlace') return null;
    calls.add(call);
    return isOpened;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(platformChannel, null));
  return calls;
}

Future<void> _showText(WidgetTester tester, String text, {bool isPlace = false}) =>
    tester.pumpWidget(
      MaterialApp(
        theme: calendarTheme(Brightness.light),
        home: Scaffold(body: LinkedText(text, isPlace: isPlace)),
      ),
    );

Future<void> _tapWords(WidgetTester tester, String words) async {
  await tester.tapOnText(find.textRange.ofSubstring(words));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a link in a description shows where it goes, then opens', (tester) async {
    final calls = _answerForAndroid(isOpened: true);
    await openDemo(tester, phoneSize);
    await tapOn(tester, find.text('Call Grandma'));

    await _tapWords(tester, 'https://meet.example.com/grandma');
    expect(find.text('meet.example.com'), findsOneWidget);
    expect(calls, isEmpty);

    await tapOn(tester, find.text('Open link'));
    expect(calls.single.method, 'openWebsite');
    expect(calls.single.arguments, {'address': 'https://meet.example.com/grandma'});
  });

  testWidgets('a place opens on a map', (tester) async {
    final calls = _answerForAndroid(isOpened: true);
    await _showText(tester, "Luigi's, Main Street 5", isPlace: true);
    await _tapWords(tester, "Luigi's, Main Street 5");

    expect(calls.single.method, 'openPlace');
    expect(calls.single.arguments, {'place': "Luigi's, Main Street 5"});
  });

  testWidgets('a place that is a video call opens as a link', (tester) async {
    await _showText(tester, 'https://meet.example.com/team', isPlace: true);
    await _tapWords(tester, 'https://meet.example.com/team');

    expect(find.text('Open this link?'), findsOneWidget);
  });

  testWidgets('Cancel opens nothing', (tester) async {
    final calls = _answerForAndroid(isOpened: true);
    await _showText(tester, 'https://a.example');
    await _tapWords(tester, 'https://a.example');
    await tapOn(tester, find.text('Cancel'));

    expect(calls, isEmpty);
  });

  testWidgets('a name before an @ is not shown as the site', (tester) async {
    await _showText(tester, 'https://bank.example@evil.example/');
    await _tapWords(tester, 'https://bank.example@evil.example/');

    expect(find.text('evil.example'), findsOneWidget);
  });

  testWidgets('a phone without an app for it says so', (tester) async {
    _answerForAndroid(isOpened: false);
    await _showText(tester, "Luigi's", isPlace: true);
    await _tapWords(tester, "Luigi's");

    expect(find.text('There is no app with maps here.'), findsOneWidget);
  });

  test('a browser searches for the place', () {
    expect(
      mapAddress("Mum & Dad's").toString(),
      'https://www.google.com/maps/search/?api=1&query=Mum+%26+Dad%27s',
    );
  });
}
