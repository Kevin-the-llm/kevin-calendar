// Calendars that the people at home share with each other.
import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/calendar_data.dart';
import 'package:kevincalendar/data/demo_shares.dart';
import 'package:kevincalendar/data/fake_calendar_api.dart';
import 'package:kevincalendar/data/models.dart';
import 'package:kevincalendar/ui/calendar_screen.dart';
import 'package:kevincalendar/ui/look.dart';
import 'package:material_ui/material_ui.dart';

import 'app_for_tests.dart';

final _sam = demoHousehold.first;

/// Puts a calendar of Sam's in Alex's list, with one event today.
Future<Calendar> _addSamsCalendar(
  FakeCalendarApi api,
  Role role, {
  bool detailsHidden = false,
}) async {
  final made = await api.createCalendar({'name': 'Band', 'colour': 'rose'});
  final calendar = await api.changeMyCalendar(made.id, {'role': role.name, 'owner': _sam.toJson()});
  final today = DateTime.now().toIso8601String().substring(0, 10);
  await api.createEvent(
    Event(
      id: 'practice',
      calendarId: calendar.id,
      allDay: false,
      start: '${today}T09:00',
      end: '${today}T10:00',
      timeZone: 'Europe/Paris',
      title: detailsHidden ? 'Busy' : 'Practice',
      detailsHidden: detailsHidden,
    ),
    key: 'practice',
  );
  return calendar;
}

void main() {
  late FakeCalendarApi api;
  late CalendarData data;

  setUp(() => api = FakeCalendarApi());

  Future<void> openCalendar(WidgetTester tester, Size size) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    data = CalendarData(api, onSignInNeeded: () {});
    await data.start();
    await tester.pumpWidget(
      MaterialApp(
        theme: calendarTheme(Brightness.light),
        home: CalendarScreen(data: data, onSignOut: () {}),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openCalendarSettings(WidgetTester tester, String name) async {
    await tapOn(tester, find.byTooltip('Settings'));
    await tapOn(tester, find.text(name).last);
  }

  for (final (device, size) in [('computer', computerSize), ('phone', phoneSize)]) {
    testWidgets('a $device shares a calendar, changes that and stops it', (tester) async {
      await openDemo(tester, size);
      if (size == phoneSize) await openSettings(tester);
      if (size == computerSize) await tapOn(tester, find.byTooltip('Settings'));
      await tapOn(tester, find.text('Family').last);

      await tapOn(tester, find.text('Share with someone'));
      await tapOn(tester, find.text('Make changes to events'));
      await tapOn(tester, find.text('Share'));
      expect(find.text('Sam'), findsOneWidget);
      expect(find.text('Make changes to events'), findsOneWidget);

      await tapOn(tester, find.text('Sam'));
      expect(find.text('Share Family with Sam'), findsOneWidget);
      await tapOn(tester, find.text('See only free or busy'));
      await tapOn(tester, find.text('Save'));
      expect(find.text('See only free or busy'), findsOneWidget);

      await tapOn(tester, find.text('Sam'));
      await tapOn(tester, find.text('Stop sharing'));
      expect(find.text('Sam'), findsNothing);
    });
  }

  testWidgets('everyone at home can get a calendar, also later', (tester) async {
    await openCalendar(tester, computerSize);
    await openCalendarSettings(tester, 'Family');

    await tapOn(tester, find.text('Share with someone'));
    await tapOn(tester, find.text('Share with'));
    await tapOn(tester, find.widgetWithText(MenuItemButton, 'Everyone at home'));
    await tapOn(tester, find.text('Share'));

    expect(find.text('Kim'), findsOneWidget);
    expect(find.text('Everyone who signs in later'), findsOneWidget);
    expect(find.text('Everyone at home has it'), findsOneWidget);
  });

  testWidgets("someone else's calendar can be looked at and left", (tester) async {
    await _addSamsCalendar(api, Role.read);
    await openCalendar(tester, computerSize);
    expect(find.text('Other calendars'), findsOneWidget);

    await tapOn(tester, find.text('Practice'));
    expect(find.byTooltip('Edit'), findsNothing);
    expect(find.byTooltip('Duplicate'), findsOneWidget);
    await tapOn(tester, find.byTooltip('Close'));

    await openCalendarSettings(tester, 'Band');
    expect(find.text('From Sam'), findsOneWidget);
    for (final words in ['Name', 'Sharing', 'Make a secret address', 'Delete calendar']) {
      expect(find.text(words), findsNothing);
    }
    await tapOn(tester, find.text('Remove calendar'));
    await tapOn(tester, find.text('Remove'));
    expect(data.findCalendar('Band'), isNull);
    expect(find.text('Band'), findsNothing);
  });

  testWidgets('a hidden event can not be changed or copied', (tester) async {
    await _addSamsCalendar(api, Role.write, detailsHidden: true);
    await openCalendar(tester, computerSize);

    await tapOn(tester, find.text('Busy'));

    for (final tooltip in ['Edit', 'Delete', 'Duplicate']) {
      expect(find.byTooltip(tooltip), findsNothing);
    }
    expect(find.byTooltip('Change reminders'), findsOneWidget);
  });

  testWidgets('the app says when someone shares a calendar', (tester) async {
    await openCalendar(tester, computerSize);

    await _addSamsCalendar(api, Role.write);
    await data.refresh();
    await tester.pump();

    expect(find.text('Sam shared Band with you'), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('sharing a calendar answers a request', (tester) async {
    api.shareRequests = [ShareRequest(id: 'r_1', person: _sam)];
    await openCalendar(tester, phoneSize);

    await tapOn(tester, find.text('Share'));
    await tapOn(tester, find.text('Calendar'));
    await tapOn(tester, find.widgetWithText(MenuItemButton, 'Work'));
    await tapOn(tester, find.text('Share').last);

    expect((await api.shares('c_work')).shares.last.role, Role.read);
    expect(find.text('Sam asks to see one of your calendars.'), findsNothing);
  });

  testWidgets('a request can be declined', (tester) async {
    api.shareRequests = [ShareRequest(id: 'r_1', person: _sam)];
    await openCalendar(tester, phoneSize);

    await tapOn(tester, find.text('No'));

    expect(api.shareRequests, isEmpty);
    expect(find.text('Sam asks to see one of your calendars.'), findsNothing);
  });

  testWidgets('the first person can make a calendar for everyone', (tester) async {
    api.offersFamily = true;
    await openCalendar(tester, computerSize);

    await tapOn(tester, find.text('Make it'));

    expect(find.text('Make it'), findsNothing);
    final family = data.calendars.last;
    expect(family.name, 'Family');
    expect((await api.shares(family.id)).everyone, Role.write);
  });

  testWidgets('someone at home can be asked for a calendar', (tester) async {
    await openDemo(tester, computerSize);
    await tapOn(tester, find.text('Add calendar'));
    await tapOn(tester, find.text('From home'));

    await tapOn(tester, find.text('Ask').first);

    expect(find.text('Asked. The calendar comes when they share it.'), findsOneWidget);
  });

  testWidgets('sharing fits large text on a small phone', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    api.shareRequests = [ShareRequest(id: 'r_1', person: _sam)];
    await openCalendar(tester, const Size(360, 640));
    expect(tester.takeException(), isNull);

    await tapOn(tester, find.text('Share'));
    expect(tester.takeException(), isNull);
  });
}
