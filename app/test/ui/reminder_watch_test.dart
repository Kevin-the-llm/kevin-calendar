// Reminders that an open page shows itself, and where a person picks them.
import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/calendar_data.dart';
import 'package:kevincalendar/data/fake_calendar_api.dart';
import 'package:kevincalendar/platform/reminder_watch.dart';
import 'package:kevincalendar/ui/calendar_screen.dart';
import 'package:kevincalendar/ui/calendar_settings.dart';
import 'package:kevincalendar/ui/look.dart';
import 'package:material_ui/material_ui.dart';

import '../data/recording_api.dart';
import 'app_for_tests.dart';

/// Keeps what was planned.
class _RecordingRinger implements Ringer {
  final plans = <List<PlannedReminder>>[];
  bool isFull = false;

  @override
  Future<void> plan(List<PlannedReminder> reminders) async {
    if (isFull) throw Exception('No space left');
    plans.add(reminders);
  }

  List<String> get titles => [for (final reminder in plans.last) reminder.title];
}

/// The app asks home what it can do once someone sees the app.
void _letPersonSeeApp(WidgetTester tester) =>
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);

void main() {
  test('reminders are planned again when something changes, and only then', () async {
    final data = CalendarData(RecordingApi(), onSignInNeeded: () {}, now: christmasNoon);
    final ringer = _RecordingRinger();
    final watch = ReminderWatch(data, ringer);
    addTearDown(watch.stop);
    expect(ringer.plans, isEmpty, reason: 'nothing is loaded yet');

    await data.start();
    await data.show(data.today, data.today.add(const Duration(days: 1)));
    await pumpEventQueue();
    expect(ringer.titles, contains('Walk'));
    expect(ringer.plans.last.length, lessThanOrEqualTo(50));
    final planCount = ringer.plans.length;

    // A calendar that isn't ticked still reminds.
    await data.setShown(data.calendars.first, false);
    expect(ringer.plans, hasLength(planCount));
    await data.setShown(data.calendars.first, true);

    final walk = data
        .entriesBetween(data.today, data.today.add(const Duration(days: 1)))
        .firstWhere((entry) => entry.title == 'Walk')
        .instance;
    await data.deleteEvent(walk);
    expect(ringer.titles, isNot(contains('Walk')));
  });

  test('a plan that could not be kept is tried again', () async {
    final data = CalendarData(RecordingApi(), onSignInNeeded: () {}, now: christmasNoon);
    final ringer = _RecordingRinger()..isFull = true;
    final watch = ReminderWatch(data, ringer);
    addTearDown(watch.stop);
    await data.start();
    await pumpEventQueue();
    expect(ringer.plans, isEmpty);

    ringer.isFull = false;
    await watch.plan();
    expect(ringer.titles, contains('Walk'));
  });

  testWidgets('a page shows a reminder when it is time, and again after a snooze', (tester) async {
    var now = DateTime.utc(2026, 12, 25, 12);
    final ringer = PageRinger(now: () => now);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = computerSize;
    addTearDown(tester.view.reset);
    final data = CalendarData(RecordingApi(), onSignInNeeded: () {}, now: christmasNoon);
    await data.start();
    await tester.pumpWidget(
      MaterialApp(
        theme: calendarTheme(Brightness.light),
        home: CalendarScreen(data: data, onSignOut: () {}, pageRinger: ringer),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> wait(Duration duration) async {
      now = now.add(duration);
      await tester.pump(duration);
      await tester.pumpAndSettle();
    }

    final at = now.add(const Duration(minutes: 5));
    await ringer.plan([
      PlannedReminder(
        key: 'dentist',
        at: at,
        eventId: 'dentist',
        start: at,
        overAt: at.add(const Duration(hours: 1)),
        title: 'Dentist',
        text: 'Today, 1:35 pm',
      ),
    ]);
    await wait(const Duration(minutes: 4));
    expect(find.text('Dentist'), findsNothing);
    await wait(const Duration(minutes: 1));
    expect(find.text('Dentist'), findsOneWidget);

    await tapOn(tester, find.text('Snooze'));
    expect(find.text('Dentist'), findsNothing);
    await wait(const Duration(minutes: 11));
    expect(find.text('Dentist'), findsOneWidget);

    await tapOn(tester, find.text('Dismiss'));
    await wait(const Duration(hours: 1));
    expect(find.text('Dentist'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    ringer.dispose();
  });

  testWidgets('an event gets a reminder of its own', (tester) async {
    await openDemo(tester, phoneSize);
    await tapOn(tester, find.text('Call Grandma'));
    expect(find.text('30 minutes before'), findsOneWidget);

    await tapOn(tester, find.byTooltip('Edit'));
    await tapOn(tester, find.byTooltip('Remove reminder'));
    await tapOn(tester, find.text('Add a reminder'));
    await tapOn(tester, find.text('1 hour before'));
    await tapOn(tester, find.text('Add a reminder'));
    await tapOn(tester, find.text('Custom…'));
    await tester.enterText(find.widgetWithText(TextField, 'How many'), '3');
    await tester.pump();
    await tapOn(tester, find.text('Add'));
    await tapOn(tester, find.text('Save'));

    await tapOn(tester, find.text('Call Grandma'));
    expect(find.text('1 hour before\n3 days before'), findsOneWidget);
  });

  testWidgets('an event can remind by email', (tester) async {
    _letPersonSeeApp(tester);
    await openDemo(tester, phoneSize);
    await tapOn(tester, find.text('Call Grandma'));
    await tapOn(tester, find.byTooltip('Edit'));
    await tapOn(tester, find.text('Add an email reminder'));
    await tapOn(tester, find.text('1 day before'));
    await tapOn(tester, find.text('Save'));

    await tapOn(tester, find.text('Call Grandma'));
    expect(find.text('30 minutes before'), findsOneWidget);
    expect(find.text('1 day before'), findsOneWidget);
  });

  testWidgets('a calendar can send emails about its all-day events', (tester) async {
    _letPersonSeeApp(tester);
    await openDemo(tester, computerSize);
    await tapOn(tester, find.byTooltip('Settings'));
    await tapOn(tester, find.widgetWithText(InkWell, 'Family').last);

    await tapOn(tester, find.text('Add an email reminder').last);
    await tapOn(tester, find.text('The day before at 5:00 pm'));

    expect(find.text('The day before at 5:00 pm'), findsOneWidget);
    expect(find.byTooltip('Remove email reminder'), findsOneWidget);
  });

  testWidgets('a home without a mail account offers no emails', (tester) async {
    final data = CalendarData(FakeCalendarApi()..sendsEmail = false, onSignInNeeded: () {});
    await data.start();
    final calendar = data.calendars.first;
    await tester.pumpWidget(
      MaterialApp(
        theme: calendarTheme(Brightness.light),
        home: CalendarSettingsScreen(data: data, calendarId: calendar.id),
      ),
    );

    expect(find.text('Add a reminder'), findsWidgets);
    expect(find.text('Add an email reminder'), findsNothing);
  });

  testWidgets('a calendar can remind of its all-day events', (tester) async {
    await openDemo(tester, computerSize);
    await tapOn(tester, find.byTooltip('Settings'));
    await tapOn(tester, find.widgetWithText(InkWell, 'Family').last);

    await tapOn(tester, find.text('Add a reminder').last);
    await tapOn(tester, find.text('The day before at 5:00 pm'));

    expect(find.text('The day before at 5:00 pm'), findsOneWidget);
  });
}
