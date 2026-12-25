import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/calendar_data.dart';
import 'package:kevincalendar/data/fake_calendar_api.dart';
import 'package:kevincalendar/data/models.dart';
import 'package:kevincalendar/ui/look.dart';
import 'package:kevincalendar/ui/side_panel.dart';
import 'package:kevincalendar/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

import 'app_for_tests.dart';

const _problem = 'There is nothing at this address.';

/// Has a subscription that doesn't work until it is tried again.
class _BrokenFeedApi extends FakeCalendarApi {
  var refreshCount = 0;

  Future<void> addBrokenFeed() async {
    final calendar = await subscribe({
      'url': 'https://club.example.com/a.ics',
      'name': 'Rowing club',
      'colour': 'rust',
    });
    final broken = {...calendar.subscription!.toJson(), 'problem': _problem};
    await changeMyCalendar(calendar.id, {'subscription': broken});
  }

  @override
  Future<Calendar> refreshSubscription(String calendarId) {
    refreshCount++;
    return super.refreshSubscription(calendarId);
  }
}

Future<void> _addFromLink(WidgetTester tester) async {
  await tapOn(tester, find.text('Add calendar'));
  await tapOn(tester, find.text('From a link'));
  await tester.enterText(
    find.widgetWithText(TextField, 'Address'),
    'https://club.example.com/a.ics',
  );
  await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Rowing club');
  await tapOn(tester, find.text('Add'));
}

void main() {
  testWidgets('a computer adds a calendar from a link', (tester) async {
    await openDemo(tester, computerSize);
    expect(find.text('Other calendars'), findsNothing);

    await _addFromLink(tester);

    expect(find.text('Other calendars'), findsOneWidget);
    expect(find.text('Rowing club'), findsOneWidget);
    expect(find.text('An event from club.example.com'), findsOneWidget);
  });

  testWidgets('a phone adds the holidays of a region', (tester) async {
    await openDemo(tester, phoneSize);
    await tapOn(tester, find.byTooltip('Menu'));
    await tapOn(tester, find.text('Add calendar'));
    await tapOn(tester, find.text('Holidays'));
    expect(tester.widget<AccentButton>(find.byType(AccentButton)).onPressed, isNull);

    await tapOn(tester, find.text('Country'));
    await tester.enterText(find.widgetWithText(TextField, 'Country'), 'fra');
    await tapOn(tester, find.text('France'));
    await tapOn(tester, find.text('Region'));
    await tapOn(tester, find.widgetWithText(MenuItemButton, 'Alsace'));
    await tapOn(tester, find.text('Add'));

    expect(find.text('Holidays (France)'), findsOneWidget);
  });

  testWidgets('an event of a subscription can only be read and copied', (tester) async {
    await openDemo(tester, computerSize);
    await _addFromLink(tester);
    await tapOn(tester, find.text('An event from club.example.com'));

    expect(find.byTooltip('Edit'), findsNothing);
    expect(find.byTooltip('Delete'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
    await tester.pumpAndSettle();
    expect(find.text('Edit event'), findsNothing);

    await tapOn(tester, find.byTooltip('Duplicate'));
    expect(find.text('Personal'), findsWidgets);
    await tapOn(tester, find.text('Save'));
    expect(find.text('An event from club.example.com'), findsNWidgets(2));
  });

  testWidgets('its reminders can be changed', (tester) async {
    await openDemo(tester, computerSize);
    await _addFromLink(tester);
    await tapOn(tester, find.text('An event from club.example.com'));
    await tapOn(tester, find.byTooltip('Change reminders'));
    await tapOn(tester, find.text('Add a reminder'));
    await tapOn(tester, find.textContaining('The day before').first);
    await tapOn(tester, find.text('Save'));

    await tapOn(tester, find.text('An event from club.example.com'));
    expect(find.textContaining('The day before'), findsOneWidget);
  });

  testWidgets('a feed that fails says why, and can be tried again', (tester) async {
    final api = _BrokenFeedApi();
    await api.addBrokenFeed();
    final data = CalendarData(api, onSignInNeeded: () {});
    addTearDown(data.dispose);
    await data.start();
    await tester.pumpWidget(
      MaterialApp(
        theme: calendarTheme(Brightness.light),
        home: Scaffold(body: SidePanel(data: data)),
      ),
    );

    await tapOn(tester, find.byTooltip("Rowing club can't be read"));
    expect(find.textContaining(_problem), findsOneWidget);
    await tapOn(tester, find.text('Try again'));

    expect(api.refreshCount, 1);
    expect(find.byIcon(Icons.warning_amber), findsNothing);
    expect(find.text('Rowing club is up to date'), findsOneWidget);
  });

  testWidgets('a secret address is made, copied, and removed', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map<Object?, Object?>)['text'] as String?;
      }
      return Future.value();
    });
    await openDemo(tester, phoneSize);
    await openSettings(tester);
    await tapOn(tester, find.text('Family'));
    await tapOn(tester, find.text('Make a secret address'));
    await tapOn(tester, find.byTooltip('Copy'));
    expect(copied, startsWith('https://calendar.example.com/feeds/'));

    await tapOn(tester, find.text('Remove the address'));
    await tapOn(tester, find.text('Remove'));
    expect(find.text('Make a secret address'), findsOneWidget);
  });
}
