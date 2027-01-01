// An event that Kevin Email found in a mail, opened in the editor.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/platform/channel.dart';
import 'package:kevincalendar/ui/event_editor.dart';
import 'package:kevincalendar/ui/kevin_help.dart';

import 'app_for_tests.dart';

const _dinner = 'add?title=Table+at+Luna&start=2026-12-29T19%3A30&place=1+Main+Street';

/// Does what MainActivity.kt does with an address from another app.
Future<void> _openLink(WidgetTester tester, String link) async {
  final call = const StandardMethodCodec().encodeMethodCall(MethodCall('openLink', link));
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    platformChannel.name,
    call,
    (_) {},
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('an event from an email waits for the sign-in, and a person saves it', (
    tester,
  ) async {
    await openApp(tester, phoneSize);
    await _openLink(tester, _dinner);
    expect(find.byType(EventEditor), findsNothing);

    await tapOn(tester, find.textContaining('Try the demo'));

    expect(find.text('Table at Luna'), findsOneWidget);
    expect(find.text('1 Main Street'), findsOneWidget);
    expect(find.text('7:30 pm'), findsOneWidget);
    expect(find.byType(KevinNote), findsNothing);
    await tapOn(tester, find.text('Save'));
    expect(find.byType(EventEditor), findsNothing);

    // The same email again.
    await _openLink(tester, _dinner);
    expect(find.textContaining('already has "Table at Luna"'), findsOneWidget);
  });

  testWidgets('the editor says what Kevin read, and what he guessed', (tester) async {
    await openDemo(tester, phoneSize);
    await _openLink(tester, '$_dinner&by=kevin&email=See+you+Tuesday');

    expect(find.text('From the email: See you Tuesday'), findsOneWidget);
    expect(find.text('Kevin guessed the end'), findsOneWidget);
  });

  testWidgets('a flight keeps both of its time zones', (tester) async {
    await openDemo(tester, phoneSize);
    await _openLink(
      tester,
      'add?title=Flight&start=2026-12-29T20%3A15&end=2026-12-30T04%3A40'
      '&zone=America%2FLos_Angeles&end_zone=America%2FNew_York',
    );

    expect(find.text('Los Angeles time'), findsOneWidget);
    expect(find.text('ends in New York time'), findsOneWidget);
  });

  testWidgets('a stay covers its last night', (tester) async {
    await openDemo(tester, phoneSize);
    await _openLink(tester, 'add?title=Stay&all_day=true&start=2026-12-29&end=2027-01-01');

    expect(find.textContaining('until Thursday 31 December'), findsOneWidget);
  });
}
