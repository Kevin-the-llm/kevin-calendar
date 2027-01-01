import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/platform/device_zone.dart';
import 'package:kevincalendar/ui/calendar_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'app_for_tests.dart';

const _tokyo = DeviceZone('Asia/Tokyo', Duration(hours: 9));

class _ZonesForTest implements DeviceZones {
  _ZonesForTest(this.zone, {this.declined});

  DeviceZone zone;
  String? declined;

  @override
  Future<DeviceZone?> read() async => zone;

  @override
  Future<String?> readDeclined() async => declined;

  @override
  Future<void> writeDeclined(String? name) async => declined = name;
}

/// Opens the demo on a device that is in [zone].
Future<_ZonesForTest> _openIn(WidgetTester tester, DeviceZone zone, {String? declined}) async {
  final realZones = deviceZones;
  addTearDown(() => deviceZones = realZones);
  final zones = _ZonesForTest(zone, declined: declined);
  deviceZones = zones;
  await openDemo(tester, phoneSize);
  await tester.pumpAndSettle();
  return zones;
}

/// The phone is put away and looked at again.
Future<void> _comeBack(WidgetTester tester) async {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await tester.pumpAndSettle();
}

final _question = find.textContaining('This device is on');

void main() {
  testWidgets('a device in another zone asks, and Yes moves the calendar there', (tester) async {
    await _openIn(tester, _tokyo);
    expect(_question, findsOneWidget);
    await tapOn(tester, find.text('Use Tokyo time'));

    final data = tester.widget<CalendarScreen>(find.byType(CalendarScreen)).data;
    expect(data.settings.timeZone, 'Asia/Tokyo');
    expect(_question, findsNothing);
  });

  testWidgets('No counts until the device is in yet another zone', (tester) async {
    final zones = await _openIn(tester, _tokyo);
    await tapOn(tester, find.text('No'));
    expect(zones.declined, 'Asia/Tokyo');
    await _comeBack(tester);
    expect(_question, findsNothing);

    zones.zone = const DeviceZone('America/New_York', Duration(hours: -5));
    await _comeBack(tester);
    expect(find.text('Use New York time'), findsOneWidget);
  });

  testWidgets('back in the zone of the calendar, a No is forgotten', (tester) async {
    final home = DeviceZone('Europe/Paris', testNow().timeZoneOffset);
    final zones = await _openIn(tester, home, declined: 'Asia/Tokyo');

    expect(zones.declined, isNull);
    expect(_question, findsNothing);
  });

  testWidgets('a zone with the same time is not worth a question', (tester) async {
    await _openIn(tester, DeviceZone('Europe/Berlin', testNow().timeZoneOffset));
    expect(_question, findsNothing);
  });

  for (final name in ['UTC', 'Etc/UTC']) {
    testWidgets('a device that only says $name does not ask', (tester) async {
      await _openIn(tester, DeviceZone(name, const Duration(hours: 1)));
      expect(_question, findsNothing);
    });
  }
}
