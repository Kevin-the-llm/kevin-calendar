// Making, changing and deleting events, in the demo.
import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/fake_calendar_api.dart';
import 'package:kevincalendar/ui/calendar_screen.dart';
import 'package:kevincalendar/ui/event_editor.dart';
import 'package:kevincalendar/ui/quick_create.dart';
import 'package:kevincalendar/ui/time_grid.dart';
import 'package:kevincalendar/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

import 'app_for_tests.dart';

Finder _field(String label) => find.widgetWithText(TextField, label);

void main() {
  testWidgets('a new event is on the calendar after saving', (tester) async {
    await openDemo(tester, phoneSize);

    await tapOn(tester, find.byTooltip('Create event'));
    await tester.enterText(_field('Title'), 'Buy stamps');
    await tapOn(tester, find.text('Save'));

    expect(find.byType(EventEditor), findsNothing);
    expect(find.text('Buy stamps'), findsOneWidget);
  });

  testWidgets('an event can be renamed and moved to another calendar', (tester) async {
    await openDemo(tester, phoneSize);

    await tapOn(tester, find.text('Call Grandma'));
    await tapOn(tester, find.byTooltip('Edit'));
    await tester.enterText(_field('Title'), 'Visit Grandma');
    await tapOn(tester, find.text('Family'));
    await tapOn(tester, find.text('Work').last);
    await tapOn(tester, find.text('Save'));

    expect(find.text('Call Grandma'), findsNothing);
    await tapOn(tester, find.text('Visit Grandma'));
    expect(find.text('Work'), findsOneWidget);
  });

  testWidgets('a deleted event comes back with Undo', (tester) async {
    await openDemo(tester, computerSize);

    await tapOn(tester, find.text('Call Grandma'));
    await tapOn(tester, find.byTooltip('Delete'));
    expect(find.text('Call Grandma'), findsNothing);

    await tapOn(tester, find.text('Undo'));
    expect(find.text('Call Grandma'), findsOneWidget);
  });

  testWidgets('an undo that fails says why', (tester) async {
    await openDemo(tester, computerSize);
    await tapOn(tester, find.text('Call Grandma'));
    await tapOn(tester, find.byTooltip('Delete'));

    final screen = tester.widget<CalendarScreen>(find.byType(CalendarScreen));
    (screen.data.api as FakeCalendarApi).isAway = true;
    await tapOn(tester, find.text('Undo'));

    expect(find.textContaining("Can't reach home right now"), findsOneWidget);
  });

  testWidgets('a click on the grid asks for a title', (tester) async {
    await openDemo(tester, computerSize);

    // Between the first and second line of the first day that is shown.
    final grid = tester.getRect(find.byType(TimeGrid));
    await tester.tapAt(Offset(grid.left + 100, grid.bottom - 30));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Buy stamps');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(find.byType(QuickCreate), findsNothing);
    expect(find.text('Buy stamps'), findsOneWidget);
  });

  testWidgets('pressing Enter twice makes one event', (tester) async {
    await openDemo(tester, computerSize);
    await tester.tapAt(tester.getRect(find.byType(TimeGrid)).center);
    await tester.pumpAndSettle();
    await tester.enterText(_field('Add a title'), 'Buy stamps');

    final field = tester.widget<TextField>(_field('Add a title'));
    field.onSubmitted!('');
    field.onSubmitted!('');
    await tester.pumpAndSettle();

    expect(find.text('Buy stamps'), findsOneWidget);
  });

  testWidgets('a click beside the all-day events makes an all-day event', (tester) async {
    await openDemo(tester, computerSize);

    final grid = tester.getRect(find.byType(TimeGrid));
    final bar = tester.getRect(find.text('Sam is away'));
    await tester.tapAt(Offset(grid.left + 80, bar.center.dy));
    await tester.pumpAndSettle();

    expect(_field('Add a title'), findsOneWidget);
    final times = find.descendant(
      of: find.byType(QuickCreate),
      matching: find.textContaining(' to '),
    );
    expect(times, findsNothing);
  });

  testWidgets('more options keeps the title', (tester) async {
    await openDemo(tester, phoneSize);
    await pickViewOnPhone(tester, 'Day');

    final grid = tester.getRect(find.byType(TimeGrid));
    await tester.longPressAt(Offset(grid.center.dx, grid.bottom - 30));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Buy stamps');
    await tapOn(tester, find.text('More options'));

    expect(find.byType(EventEditor), findsOneWidget);
    expect(find.text('Buy stamps'), findsOneWidget);
  });

  testWidgets('closing with changes asks first', (tester) async {
    await openDemo(tester, phoneSize);

    await tapOn(tester, find.byTooltip('Create event'));
    await tester.enterText(_field('Title'), 'Buy stamps');
    await tapOn(tester, find.byTooltip('Close without saving'));
    await tapOn(tester, find.text('Keep editing'));
    expect(find.byType(EventEditor), findsOneWidget);

    await tapOn(tester, find.byTooltip('Close without saving'));
    await tapOn(tester, find.text('Discard'));
    expect(find.byType(EventEditor), findsNothing);
  });

  testWidgets('an event can be in another time zone and colour', (tester) async {
    await openDemo(tester, phoneSize);

    await tapOn(tester, find.byTooltip('Create event'));
    await tester.enterText(_field('Title'), 'Call Tokyo');
    await tapOn(tester, find.text('Paris time'));
    await tester.enterText(_field('City or time zone'), 'tok');
    await tester.pumpAndSettle();
    await tapOn(tester, find.text('Tokyo'));
    await tapOn(tester, find.text('Calendar colour'));
    await tapOn(tester, find.byTooltip('Rose'));

    expect(find.text('Tokyo time'), findsOneWidget);
    expect(find.text('Rose'), findsOneWidget);
  });

  testWidgets('an event can have a colour that the person mixed', (tester) async {
    await openDemo(tester, phoneSize);

    await tapOn(tester, find.byTooltip('Create event'));
    await tester.enterText(_field('Title'), 'Pink party');
    await tapOn(tester, find.text('Calendar colour'));
    await tapOn(tester, find.text('Mix your own…'));
    await tester.enterText(_field('Code'), 'c218');
    await tester.pump();
    expect(find.text('A code looks like #C2185B'), findsOneWidget);
    // A red at the very end of the slider of colours.
    await tester.enterText(_field('Code'), 'ff0001');
    await tester.pump();
    await tester.enterText(_field('Code'), 'c2185b');
    await tester.pump();
    await tapOn(tester, find.text('Use this colour'));
    expect(find.text('Your own colour'), findsOneWidget);

    await tapOn(tester, find.text('Save'));
    await tapOn(tester, find.text('Pink party'));
    await tapOn(tester, find.byTooltip('Edit'));
    expect(find.text('Your own colour'), findsOneWidget);
  });

  testWidgets('an event can repeat by a rule of its own', (tester) async {
    await openDemo(tester, computerSize);

    await tapOn(tester, find.text('Create'));
    await tester.enterText(_field('Title'), 'Water plants');
    await tapOn(tester, find.text('All day'));
    await tapOn(tester, find.text("Doesn't repeat"));
    await tapOn(tester, find.text('Custom…'));
    await tapOn(tester, find.text('week'));
    await tapOn(tester, find.text('day').last);
    await tapOn(tester, find.text('Never ends'));
    await tapOn(tester, find.text('Ends after some times').last);
    await tester.enterText(find.byType(TextField).last, '1');
    await tapOn(tester, find.text('Done'));
    expect(find.text('Every day, once'), findsOneWidget);

    await tapOn(tester, find.text('Save'));
    expect(find.text('Water plants'), findsOneWidget);
  });

  testWidgets('a change to a repeating event asks what it covers', (tester) async {
    await openDemo(tester, phoneSize);
    await tapOn(tester, find.byTooltip('Create event'));
    await tester.enterText(_field('Title'), 'Water plants');
    await tapOn(tester, find.text("Doesn't repeat"));
    await tapOn(tester, find.text('Every day'));
    await tapOn(tester, find.text('Save'));

    await tapOn(tester, find.text('Water plants').first);
    await tapOn(tester, find.byTooltip('Edit'));
    await tester.enterText(_field('Title'), 'Water the tree');
    await tapOn(tester, find.text('Save'));
    expect(find.text('Change repeating event'), findsOneWidget);
    await tapOn(tester, find.widgetWithText(AccentButton, 'Save').last);

    expect(find.text('Water the tree'), findsOneWidget);
    expect(find.text('Water plants'), findsWidgets);
  });

  testWidgets('one time of a weekly event can move to another day', (tester) async {
    await openDemo(tester, phoneSize);
    await tapOn(tester, find.byTooltip('Create event'));
    await tester.enterText(_field('Title'), 'Choir');
    await tapOn(tester, find.text("Doesn't repeat"));
    await tapOn(tester, find.textContaining('Every week on'));
    await tapOn(tester, find.text('Save'));

    await tapOn(tester, find.text('Choir').first);
    final rule = tester.widget<Text>(find.textContaining('Every week on')).data!;
    await tapOn(tester, find.byTooltip('Edit'));
    await tapOn(tester, find.byIcon(Icons.schedule));
    await tapOn(tester, find.text('15').last);
    await tapOn(tester, find.text('OK'));
    await tapOn(tester, find.text('Save'));
    await tapOn(tester, find.text('This event'));
    await tapOn(tester, find.widgetWithText(AccentButton, 'Save').last);

    // The rest of the series is still on its own day.
    await tester.scrollUntilVisible(find.text('Choir'), 200);
    await tapOn(tester, find.text('Choir').last);
    expect(find.text(rule), findsOneWidget);
  });

  testWidgets('the editor fits large text on a small phone', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await openDemo(tester, const Size(360, 640));

    await tapOn(tester, find.byTooltip('Create event'));
    expect(tester.takeException(), isNull);

    await tapOn(tester, find.text("Doesn't repeat"));
    await tapOn(tester, find.text('Custom…'));
    expect(tester.takeException(), isNull);
  });
}
