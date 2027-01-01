// Inviting people, answering them, and finding a time, in the demo.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/calendar_data.dart';
import 'package:kevincalendar/data/fake_calendar_api.dart';
import 'package:kevincalendar/ui/calendar_screen.dart';
import 'package:kevincalendar/ui/find_time.dart';
import 'package:kevincalendar/ui/trash_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'app_for_tests.dart';

Finder _field(String label) => find.widgetWithText(TextField, label);

CalendarData _dataOf(WidgetTester tester) =>
    tester.widget<CalendarScreen>(find.byType(CalendarScreen)).data;

FakeCalendarApi _apiOf(WidgetTester tester) => _dataOf(tester).api as FakeCalendarApi;

/// Opens the editor for Call Grandma, which is today at 11:00.
Future<void> _editCall(WidgetTester tester) async {
  await tapOn(tester, find.text('Call Grandma'));
  await tapOn(tester, find.byTooltip('Edit'));
}

Future<void> _typeGuest(WidgetTester tester, String text) async {
  await tester.ensureVisible(_field('Add guests'));
  await tester.enterText(_field('Add guests'), text);
  await tester.pumpAndSettle();
}

Future<void> _inviteSam(WidgetTester tester) async {
  await _typeGuest(tester, 'sa');
  await tapOn(tester, find.widgetWithText(ListTile, 'Sam'));
}

void main() {
  for (final size in [phoneSize, computerSize]) {
    testWidgets('someone at home is invited, at $size', (tester) async {
      await openDemo(tester, size);
      await _editCall(tester);
      await _inviteSam(tester);
      expect(find.byTooltip('Remove Sam'), findsOneWidget);
      await tapOn(tester, find.text('Save'));

      expect(find.text('Send this to 1 guest?'), findsOneWidget);
      await tapOn(tester, find.text('Send'));
      await tapOn(tester, find.text('Call Grandma'));
      expect(find.text('1 guest: 1 no answer yet'), findsOneWidget);
      expect(find.text('Send now'), findsNothing);
    });
  }

  testWidgets('guests who were not told can be told later', (tester) async {
    await openDemo(tester, phoneSize);
    await _editCall(tester);
    await _inviteSam(tester);
    await tapOn(tester, find.text('Save'));
    await tapOn(tester, find.text("Don't send"));

    await tapOn(tester, find.text('Call Grandma'));
    expect(find.text('1 guest not told yet'), findsOneWidget);
    await tapOn(tester, find.text('Send now'));
    expect(find.text('1 guest not told yet'), findsNothing);
  });

  testWidgets('an address that was only typed is invited too', (tester) async {
    await openDemo(tester, phoneSize);
    await _editCall(tester);
    await _typeGuest(tester, 'kai@example.org');
    await tapOn(tester, find.text('Save'));
    await tapOn(tester, find.text('Send'));

    await tapOn(tester, find.text('Call Grandma'));
    expect(find.text('kai@example.org'), findsOneWidget);
  });

  testWidgets('half an address is not lost', (tester) async {
    await openDemo(tester, phoneSize);
    await _editCall(tester);
    await _typeGuest(tester, 'kai');
    await tapOn(tester, find.text('Save'));

    expect(find.textContaining('Type the whole email address'), findsOneWidget);
    expect(find.text('Edit event'), findsOneWidget);
  });

  testWidgets('saving without guests asks nothing', (tester) async {
    await openDemo(tester, phoneSize);
    await _editCall(tester);
    await tester.enterText(_field('Title'), 'Call Grandpa');
    await tapOn(tester, find.text('Save'));

    expect(find.textContaining('Send this'), findsNothing);
  });

  testWidgets('deleting an event asks whether to tell the guests', (tester) async {
    await openDemo(tester, phoneSize);
    await _editCall(tester);
    await _inviteSam(tester);
    await tapOn(tester, find.text('Save'));
    await tapOn(tester, find.text('Send'));
    await tapOn(tester, find.text('Call Grandma'));
    await tapOn(tester, find.byTooltip('Delete'));

    expect(find.text('Tell 1 guest that this is cancelled?'), findsOneWidget);
    await tapOn(tester, find.text('Send'));
    expect(find.text('Call Grandma'), findsNothing);
  });

  testWidgets('guests can hear that an event is back from the trash', (tester) async {
    await openDemo(tester, phoneSize);
    await _editCall(tester);
    await _inviteSam(tester);
    await tapOn(tester, find.text('Save'));
    await tapOn(tester, find.text("Don't send"));
    await tapOn(tester, find.text('Call Grandma'));
    await tapOn(tester, find.byTooltip('Delete'));
    await tapOn(tester, find.text("Don't send"));
    unawaited(openTrash(tester.element(find.byType(CalendarScreen)), _dataOf(tester)));
    await tester.pumpAndSettle();

    await tapOn(tester, find.byTooltip('Restore Call Grandma'));

    expect(find.text('Send this to 1 guest?'), findsOneWidget);
  });

  for (final size in [phoneSize, computerSize]) {
    testWidgets('an invitation is answered from the top bar, at $size', (tester) async {
      await openDemo(tester, size);
      await tapOn(tester, find.byTooltip('1 invitation'));
      await tapOn(tester, find.text('Maybe'));
      expect(find.text('You answered them all.'), findsOneWidget);
      await tapOn(tester, find.byTooltip('Close'));

      expect(find.byTooltip('1 invitation'), findsNothing);
      // It is on Monday, and a computer shows a week.
      if (size == computerSize) await tapOn(tester, find.byTooltip('Next week'));
      await tapOn(tester, find.text('Board games'));
      expect(find.text('2 guests: 1 yes, 1 maybe'), findsOneWidget);
      expect(find.text('Add a note'), findsOneWidget);
    });
  }

  testWidgets('a declined event is struck out, and can be hidden', (tester) async {
    await openDemo(tester, phoneSize);
    await tapOn(tester, find.text('Board games'));
    await tapOn(tester, find.text('No'));
    await tapOn(tester, find.byTooltip('Close'));
    expect(find.text('Board games'), findsOneWidget);

    await openSettings(tester);
    await tapOn(tester, find.text('Show declined events'));
    await tapOn(tester, find.byTooltip('Back'));
    expect(find.text('Board games'), findsNothing);
  });

  testWidgets("a guest doesn't change who is invited", (tester) async {
    await openDemo(tester, phoneSize);
    await tapOn(tester, find.text('Board games'));
    await tapOn(tester, find.byTooltip('Edit'));

    expect(_field('Add guests'), findsNothing);
  });

  testWidgets('an answer that fails says why, and can be given again', (tester) async {
    await openDemo(tester, phoneSize);
    final api = _apiOf(tester);
    await tapOn(tester, find.text('Board games'));
    api.isAway = true;
    await tapOn(tester, find.text('Yes'));
    expect(find.textContaining("Can't reach home right now"), findsOneWidget);

    api.isAway = false;
    await tapOn(tester, find.text('Yes'));
    expect(find.text('2 guests: 2 yes'), findsOneWidget);
  });

  for (final size in [phoneSize, computerSize]) {
    testWidgets('a time for everyone is found, at $size', (tester) async {
      await openDemo(tester, size);
      await _editCall(tester);
      await _inviteSam(tester);
      await tapOn(tester, find.text('Find a time'));
      // Sam works until noon. It is ten past twelve on this Friday.
      expect(find.text('Busy then: Sam.'), findsOneWidget);
      await tapOn(tester, find.byType(ChoiceChip).first);
      expect(find.text('Nobody is busy then.'), findsOneWidget);
      await tapOn(tester, find.text('Use this time'));

      expect(find.byType(FindTimePage), findsNothing);
      expect(find.text('12:30 pm'), findsOneWidget);
      expect(find.text('1:15 pm'), findsOneWidget);
    });
  }
}
