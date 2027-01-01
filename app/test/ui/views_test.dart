// The month, year and schedule, the small month and the settings that change
// how they are drawn. Everything is in the demo, around today.
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/days.dart';
import 'package:kevincalendar/ui/dates.dart';
import 'package:kevincalendar/ui/mini_month.dart';
import 'package:kevincalendar/ui/month_grid.dart';
import 'package:kevincalendar/ui/schedule_list.dart';
import 'package:kevincalendar/ui/time_grid.dart';
import 'package:kevincalendar/ui/top_bar.dart';
import 'package:kevincalendar/ui/year_grid.dart';
import 'package:material_ui/material_ui.dart';

import 'app_for_tests.dart';

DateTime _today() {
  // The demo is in Paris. Today there can differ from the test machine's.
  final day = find.byType(MiniMonth).evaluate().single.widget as MiniMonth;
  return day.today;
}

String _titleOfComputer(WidgetTester tester) =>
    tester.widget<WideTopBar>(find.byType(WideTopBar)).title;

void main() {
  testWidgets('the month shows today, and its number opens the day', (tester) async {
    await openDemo(tester, computerSize);
    await pickViewOnComputer(tester, 'Month');
    expect(find.byType(MonthGrid), findsOneWidget);
    expect(find.textContaining('Call Grandma'), findsOneWidget);

    final number = find.descendant(
      of: find.byType(MonthGrid),
      matching: find.bySemanticsLabel(RegExp('^Today')),
    );
    await tapOn(tester, number);

    expect(find.byType(TimeGrid), findsOneWidget);
  });

  testWidgets('the arrows and the wheel change the month', (tester) async {
    await openDemo(tester, computerSize);
    await pickViewOnComputer(tester, 'Month');
    final thisMonth = monthOf(_today());

    await tapOn(tester, find.byTooltip('Next month'));
    expect(_titleOfComputer(tester), monthAndYear(addMonths(thisMonth, 1)));

    final wheel = TestPointer(1, PointerDeviceKind.mouse)
      ..hover(tester.getCenter(find.byType(MonthGrid)));
    await tester.sendEventToBinding(wheel.scroll(const Offset(0, 100)));
    await tester.sendEventToBinding(wheel.scroll(const Offset(0, 100)));
    await tester.pumpAndSettle();
    expect(_titleOfComputer(tester), monthAndYear(addMonths(thisMonth, 2)));

    await tapOn(tester, find.text('Today'));
    expect(_titleOfComputer(tester), monthAndYear(thisMonth));
  });

  testWidgets('a full day in the month lists the rest', (tester) async {
    await openDemo(tester, const Size(1440, 620));
    await pickViewOnComputer(tester, 'Month');

    await tapOn(tester, find.textContaining(' more').first);

    expect(find.byType(EntryCard), findsAtLeastNWidgets(2));
  });

  testWidgets('a month in the year opens', (tester) async {
    await openDemo(tester, computerSize);
    await pickViewOnComputer(tester, 'Year');
    expect(find.byType(YearGrid), findsOneWidget);
    expect(_titleOfComputer(tester), '${_today().year}');

    await tapOn(tester, find.widgetWithText(TextButton, 'March'));

    expect(_titleOfComputer(tester), 'March ${_today().year}');
  });

  testWidgets('the small month jumps to a day', (tester) async {
    await openDemo(tester, phoneSize);
    await pickViewOnPhone(tester, 'Day');

    await tapOn(tester, find.byIcon(Icons.keyboard_arrow_down));
    final nextMonth = addMonths(_today(), 1);
    await tapOn(tester, find.byTooltip('Later month'));
    await tapOn(tester, find.bySemanticsLabel(fullDay(addDays(nextMonth, 14))));

    expect(find.byType(MiniMonth), findsNothing);
    expect(find.textContaining(monthName(nextMonth)), findsOneWidget);
    expect(find.text('15'), findsOneWidget);
  });

  testWidgets('the schedule loads later and earlier events', (tester) async {
    await openDemo(tester, phoneSize);
    expect(find.byType(ScheduleList), findsOneWidget);

    await tester.fling(find.byType(ScheduleList), const Offset(0, -9000), 9000);
    await tester.pumpAndSettle();
    expect(find.text('Call Grandma'), findsNothing);

    await tapOn(tester, find.byTooltip('Go to today'));
    expect(find.text('Call Grandma'), findsOneWidget);

    // The days before today in this month, and then the end of the list.
    await tester.fling(find.byType(ScheduleList), const Offset(0, 9000), 9000);
    await tester.pumpAndSettle();
    await tapOn(tester, find.text('Show earlier events'));
    await tester.drag(find.byType(ScheduleList), const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(find.text('Call Grandma'), findsNothing);
  });

  testWidgets('settings change how the week is drawn', (tester) async {
    await openDemo(tester, computerSize);
    await tapOn(tester, find.byTooltip('Settings'));
    await tapOn(tester, find.text('Week starts on'));
    await tapOn(tester, find.widgetWithText(MenuItemButton, 'Sunday'));
    await tapOn(tester, find.text('Show week numbers'));
    await tapOn(tester, find.text('Second time zone'));
    await tapOn(tester, find.text('Tokyo'));
    await tapOn(tester, find.byTooltip('Back'));

    final grid = tester.widget<TimeGrid>(find.byType(TimeGrid));
    expect(grid.days.first.weekday, DateTime.sunday);
    expect(find.text('W${weekNumber(grid.days.first)}'), findsOneWidget);
    expect(find.text('4 pm'), findsNWidgets(2));
  });

  testWidgets('the week can have the hours of three zones', (tester) async {
    await openDemo(tester, computerSize);
    await tapOn(tester, find.byTooltip('Settings'));
    expect(find.text('Third time zone'), findsNothing);
    await tapOn(tester, find.text('Second time zone'));
    await tapOn(tester, find.text('Tokyo'));
    await tapOn(tester, find.text('Third time zone'));
    await tapOn(tester, find.text('New York'));
    await tapOn(tester, find.byTooltip('Back'));

    expect(find.text('4 pm'), findsNWidgets(3));
    final heads = [
      for (final zone in ['New York', 'Tokyo', 'Paris']) tester.getCenter(find.text(zone)).dx,
    ];
    expect(heads, [...heads]..sort());
  });

  testWidgets('the world clock says what time it is in other cities', (tester) async {
    await openDemo(tester, computerSize);
    await tapOn(tester, find.byTooltip('Settings'));
    await tapOn(tester, find.text('Add a city'));
    await tapOn(tester, find.text('Tokyo'));
    await tapOn(tester, find.text('Add a city'));
    await tapOn(tester, find.text('London'));
    await tapOn(tester, find.byTooltip('Remove London'));
    await tapOn(tester, find.byTooltip('Back'));

    final inTokyo = testNow().toUtc().add(const Duration(hours: 9));
    final time = const TimeWords(uses24Hours: false).time(inTokyo);
    expect(find.text('World clock'), findsOneWidget);
    expect(find.textContaining(time), findsOneWidget);
    expect(find.text('London'), findsNothing);
  });

  testWidgets('a day late in the week has the number of its week', (tester) async {
    await openDemo(tester, computerSize);
    await tapOn(tester, find.byTooltip('Settings'));
    await tapOn(tester, find.text('Show week numbers'));
    await tapOn(tester, find.byTooltip('Back'));
    final monday = tester.widget<TimeGrid>(find.byType(TimeGrid)).days.first;
    await pickViewOnComputer(tester, 'Day');

    // From today to the Sunday of this week.
    final today = tester.widget<TimeGrid>(find.byType(TimeGrid)).days.first;
    for (var day = today; day.weekday != DateTime.sunday; day = addDays(day, 1)) {
      await tapOn(tester, find.byTooltip('Next day'));
    }

    expect(tester.widget<TimeGrid>(find.byType(TimeGrid)).days.first.weekday, DateTime.sunday);
    expect(find.text('W${weekNumber(monday)}'), findsOneWidget);
  });

  testWidgets('without weekends the week and the month have five days', (tester) async {
    await openDemo(tester, computerSize);
    await tapOn(tester, find.byTooltip('Settings'));
    await tapOn(tester, find.text('Show weekends'));
    await tapOn(tester, find.byTooltip('Back'));
    expect(tester.widget<TimeGrid>(find.byType(TimeGrid)).days, hasLength(5));

    await pickViewOnComputer(tester, 'Month');
    final monthDays = tester.widget<MonthGrid>(find.byType(MonthGrid)).days;
    expect(monthDays.where((day) => day.weekday > DateTime.friday), isEmpty);
  });

  for (final view in ['Schedule', 'Day', '3 days', 'Week', 'Month']) {
    testWidgets('$view fits large text on a small phone', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await openDemo(tester, const Size(360, 640));

      await pickViewOnPhone(tester, view);

      expect(tester.takeException(), isNull);
    });
  }
}
