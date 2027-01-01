// Printing what is on the screen.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/calendar_data.dart';
import 'package:kevincalendar/data/days.dart';
import 'package:kevincalendar/data/fake_calendar_api.dart';
import 'package:kevincalendar/platform/printer.dart';
import 'package:kevincalendar/ui/calendar_view.dart';
import 'package:kevincalendar/ui/print_page.dart';
import 'package:material_ui/material_ui.dart';

import 'app_for_tests.dart';

class _FakePrinter implements Printer {
  final titles = <String>[];
  String html = '';
  bool? isWide;
  bool canPrint = true;

  @override
  Future<bool> printPage(String html, {required String title, required bool isWide}) async {
    titles.add(title);
    this.html = html;
    this.isWide = isWide;
    return canPrint;
  }
}

void main() {
  late _FakePrinter paper;

  setUp(() {
    final realPrinter = printer;
    paper = _FakePrinter();
    printer = paper;
    addTearDown(() => printer = realPrinter);
  });

  testWidgets('a computer prints each view', (tester) async {
    await openDemo(tester, computerSize);
    for (final view in ['Week', 'Month', 'Year', 'Day', 'Schedule']) {
      await pickViewOnComputer(tester, view);
      await tapOn(tester, find.byTooltip('Print'));
      final isList = view == 'Day' || view == 'Schedule';
      expect(paper.isWide, !isList, reason: view);
      expect(paper.html.contains('Call Grandma'), view != 'Year', reason: view);
    }
    expect(paper.titles, [
      'December 2026',
      'December 2026',
      '2026',
      'Friday 25 December 2026',
      'Dec 2026 to Jan 2027',
    ]);
  });

  testWidgets('a phone prints from the drawer', (tester) async {
    await openDemo(tester, phoneSize);
    await tapOn(tester, find.byTooltip('Menu'));
    await tapOn(tester, find.text('Print'));

    expect(find.byType(Drawer), findsNothing);
    expect(paper.html, contains('<b>Call Grandma</b>'));
  });

  testWidgets('Ctrl+P prints, and says so when the device cannot', (tester) async {
    paper.canPrint = false;
    await openDemo(tester, computerSize);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();

    expect(paper.titles, hasLength(1));
    expect(find.text("This device can't print."), findsOneWidget);
  });

  testWidgets('a title never becomes code of the page', (tester) async {
    await openDemo(tester, computerSize);
    await tapOn(tester, find.text('Create'));
    await tester.enterText(
      find.widgetWithText(TextField, 'Title'),
      '<img src=x onerror="alert(1)">',
    );
    await tapOn(tester, find.text('Save'));
    await tapOn(tester, find.byTooltip('Print'));

    expect(paper.html, contains('&lt;img src=x onerror=&quot;alert(1)&quot;&gt;'));
    expect(paper.html, isNot(contains('<img')));
  });

  test('a mixed colour is printed as it is', () async {
    final data = CalendarData(FakeCalendarApi(), onSignInNeeded: () {});
    addTearDown(data.dispose);
    await data.start(listens: false);
    for (final calendar in data.calendars) {
      await data.changeMyCalendar(calendar, {'colour': '#C2185B'});
    }
    final day = data.today;
    await data.show(day, addDays(day, 1));
    final page = writePrintPage(data, CalendarView.day, [day], day: day);

    expect(page.html, contains('border-left-color: #C2185B'));
  });
}
