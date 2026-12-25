// Dragging events and empty places, with a mouse and with a finger.
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/ui/day_drag.dart';
import 'package:kevincalendar/ui/time_grid.dart';
import 'package:material_ui/material_ui.dart';

import 'app_for_tests.dart';

/// An hour is this high.
const _hour = 56.0;

/// The block of an event, by its title and a part of its time.
Finder _block(String title, String time) => find.bySemanticsLabel(RegExp('^$title, .*$time'));

Future<void> _dragWithMouse(WidgetTester tester, Offset from, Offset by) async {
  final mouse = await tester.startGesture(from, kind: PointerDeviceKind.mouse);
  await mouse.moveBy(by / 2);
  await tester.pump();
  await mouse.moveBy(by / 2);
  await tester.pump();
  await mouse.up();
  await tester.pumpAndSettle();
}

/// Holds a finger down until the long press counts.
Future<TestGesture> _holdFinger(WidgetTester tester, Offset at) async {
  final finger = await tester.startGesture(at);
  await tester.pump(const Duration(milliseconds: 600));
  return finger;
}

Future<void> _openDay(WidgetTester tester) async {
  await openDemo(tester, computerSize);
  await pickViewOnComputer(tester, 'Day');
}

void main() {
  testWidgets('a mouse moves an event, and Undo moves it back', (tester) async {
    await _openDay(tester);

    final block = _block('Call Grandma', '11:00 to 11:45 am');
    await _dragWithMouse(tester, tester.getCenter(block), const Offset(0, 2 * _hour));

    expect(_block('Call Grandma', '1:00 to 1:45 pm'), findsOneWidget);
    await tapOn(tester, find.text('Undo'));
    expect(_block('Call Grandma', '11:00 to 11:45 am'), findsOneWidget);
  });

  testWidgets('a mouse changes the length at an edge', (tester) async {
    await _openDay(tester);

    final block = tester.getRect(_block('Walk', '2:00 to 3:30 pm'));
    await _dragWithMouse(tester, block.bottomCenter - const Offset(0, 3), const Offset(0, _hour));
    expect(_block('Walk', '2:00 to 4:30 pm'), findsOneWidget);

    await _dragWithMouse(tester, block.topCenter + const Offset(0, 3), const Offset(0, _hour / 4));
    expect(_block('Walk', '2:15 to 4:30 pm'), findsOneWidget);
  });

  testWidgets('a mouse draws a new event', (tester) async {
    await _openDay(tester);

    final walk = tester.getRect(_block('Walk', '2:00'));
    final fourOClock = Offset(walk.center.dx, walk.top + 2 * _hour);
    await _dragWithMouse(tester, fourOClock + const Offset(0, 2), const Offset(0, 1.5 * _hour));

    expect(find.textContaining('4:00 to 5:45 pm'), findsAtLeastNWidgets(1));
    await tester.enterText(find.byType(TextField), 'Bake');
    await tapOn(tester, find.text('Save'));
    expect(_block('Bake', '4:00 to 5:45 pm'), findsOneWidget);
  });

  testWidgets('a repeating event asks what moves', (tester) async {
    await _openDay(tester);
    await tapOn(tester, find.text('Call Grandma'));
    await tapOn(tester, find.byTooltip('Edit'));
    await tapOn(tester, find.text("Doesn't repeat"));
    await tapOn(tester, find.text('Every day'));
    await tapOn(tester, find.text('Save'));
    await pickViewOnComputer(tester, 'Day');

    final block = _block('Call Grandma', '11:00');
    await _dragWithMouse(tester, tester.getCenter(block), const Offset(0, _hour));
    await tapOn(tester, find.text('This and following events'));
    await tapOn(tester, find.text('Move'));
    await tapOn(tester, find.byTooltip('Next day'));
    expect(_block('Call Grandma', '12:00 to 12:45 pm'), findsOneWidget);

    await tapOn(tester, find.text('Undo'));
    expect(_block('Call Grandma', '11:00'), findsOneWidget);
  });

  testWidgets('an event goes to another day of the month', (tester) async {
    await openDemo(tester, computerSize);
    await pickViewOnComputer(tester, 'Month');
    final before = tester.getRect(_block('Call Grandma', '11:00'));
    final week = tester.getRect(find.byType(DropDays).first);

    // A week up or down, to a day that is always on the screen.
    final isFirstWeek = before.top < week.bottom;
    final byAWeek = Offset(0, isFirstWeek ? week.height : -week.height);
    await _dragWithMouse(tester, before.center, byAWeek);

    final after = tester.getRect(_block('Call Grandma', '11:00'));
    expect(after.left, before.left);
    expect((after.top - before.top).sign, byAWeek.dy.sign);
  });

  testWidgets('a finger moves an event after a long press', (tester) async {
    await openDemo(tester, phoneSize);
    await pickViewOnPhone(tester, 'Day');

    final block = _block('Call Grandma', '11:00');
    final finger = await _holdFinger(tester, tester.getCenter(block));
    await finger.moveBy(const Offset(0, _hour));
    await tester.pump();
    await finger.up();
    await tester.pumpAndSettle();

    expect(_block('Call Grandma', '12:00 to 12:45 pm'), findsOneWidget);
  });

  testWidgets('a long press gives handles that change the length', (tester) async {
    await openDemo(tester, phoneSize);
    await pickViewOnPhone(tester, 'Day');
    final block = tester.getRect(_block('Walk', '2:00'));

    final finger = await _holdFinger(tester, block.center);
    await finger.up();
    await tester.pumpAndSettle();
    final column = tester.getRect(find.byType(DropDays));
    await tester.dragFrom(
      Offset(column.left + column.width * 0.75, block.bottom + 1),
      const Offset(0, _hour),
    );
    await tester.pumpAndSettle();

    expect(_block('Walk', '2:00 to 4:30 pm'), findsOneWidget);
  });

  testWidgets('the end of an event that ends at midnight has its handle', (tester) async {
    await openDemo(tester, phoneSize);
    await pickViewOnPhone(tester, 'Day');
    await tester.drag(find.byType(TimeGrid), const Offset(0, -24 * _hour));
    await tester.pumpAndSettle();

    final hours = tester.getRect(find.byType(DropDays));
    final elevenOClock = Offset(hours.center.dx, _bottomOfDay(tester) - _hour + 5);
    final creating = await _holdFinger(tester, elevenOClock);
    await creating.up();
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Bake');
    await tapOn(tester, find.text('Save'));

    final block = tester.getRect(_block('Bake', '11:00'));
    final picking = await _holdFinger(tester, block.center);
    await picking.up();
    await tester.pumpAndSettle();
    await tester.dragFrom(
      Offset(hours.left + hours.width * 0.75, block.bottom - 3),
      const Offset(0, -_hour / 2),
    );
    await tester.pumpAndSettle();

    expect(_block('Bake', '11:00 to 11:30 pm'), findsOneWidget);
  });
}

/// Where midnight is on the screen, once the hours are scrolled to the end.
double _bottomOfDay(WidgetTester tester) => tester.getRect(find.byType(TimeGrid)).bottom;
