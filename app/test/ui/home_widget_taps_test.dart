// What the app opens after a tap on a widget of the home screen.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/platform/channel.dart';
import 'package:kevincalendar/ui/event_editor.dart';
import 'package:kevincalendar/ui/settings_screen.dart';
import 'package:kevincalendar/ui/time_grid.dart';
import 'package:material_ui/material_ui.dart';

import 'app_for_tests.dart';

/// Opens the demo as on a phone, where Android can call the app.
Future<void> _openOnAndroid(WidgetTester tester) async {
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    platformChannel,
    (call) async => call.method == 'noticeState' ? 'on' : null,
  );
  addTearDown(() => messenger.setMockMethodCallHandler(platformChannel, null));
  await openDemo(tester, phoneSize);
}

/// Calls the app like MainActivity.kt does after a tap.
Future<void> _callFromAndroid(WidgetTester tester, String method, [Object? argument]) async {
  final call = platformChannel.codec.encodeMethodCall(MethodCall(method, argument));
  // The answer only comes once the person closes what opens.
  unawaited(
    tester.binding.defaultBinaryMessenger.handlePlatformMessage(platformChannel.name, call, (_) {}),
  );
  await tester.pumpAndSettle();
}

void main() {
  final onAndroid = TargetPlatformVariant.only(TargetPlatform.android);

  testWidgets('a day opens, in place of another screen', (tester) async {
    await _openOnAndroid(tester);
    await openSettings(tester);

    await _callFromAndroid(tester, 'openDay', '2026-12-27');

    expect(find.byType(SettingsScreen), findsNothing);
    expect(find.byType(TimeGrid), findsOneWidget);
    expect(find.text('Dinner with Sam'), findsOneWidget);
  }, variant: onAndroid);

  testWidgets('a day does not throw away an event that is being written', (tester) async {
    await _openOnAndroid(tester);
    await tapOn(tester, find.byTooltip('Create event'));
    await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Buy stamps');

    await _callFromAndroid(tester, 'openDay', '2026-12-27');

    expect(find.text('Buy stamps'), findsOneWidget);
  }, variant: onAndroid);

  testWidgets('the create button opens a new event', (tester) async {
    await _openOnAndroid(tester);

    await _callFromAndroid(tester, 'createEvent');

    expect(find.byType(EventEditor), findsOneWidget);
    expect(find.text('New event'), findsOneWidget);
  }, variant: onAndroid);
}
