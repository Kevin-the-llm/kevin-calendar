import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/calendar_entry.dart';
import 'package:kevincalendar/platform/channel.dart';
import 'package:kevincalendar/ui/all_day_row.dart';
import 'package:kevincalendar/ui/event_block.dart';
import 'package:kevincalendar/ui/event_editor.dart';
import 'package:kevincalendar/ui/month_grid.dart';
import 'package:kevincalendar/ui/quick_create.dart';
import 'package:kevincalendar/ui/task_mark.dart';
import 'package:kevincalendar/ui/time_drag.dart';
import 'package:kevincalendar/ui/time_grid.dart';
import 'package:material_ui/material_ui.dart';

import 'app_for_tests.dart';

const _untimedTask = 'Return library books';
const _timedTask = 'Put the bins out';

/// Answers for Android. Returns the arguments of each call to open Kevin Tasks.
List<Object?> _answerForAndroid({required bool isOpened}) {
  final calls = <Object?>[];
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(platformChannel, (MethodCall call) async {
    if (call.method != 'openKevinTasks') return null;
    calls.add(call.arguments);
    return isOpened;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(platformChannel, null));
  return calls;
}

void main() {
  testWidgets('a task without a time is above the hours, with a round mark', (tester) async {
    await openDemo(tester, computerSize);

    final task = find.widgetWithText(EventBlock, _untimedTask);
    expect(find.descendant(of: find.byType(AllDayRow), matching: task), findsOneWidget);
    expect(find.descendant(of: task, matching: find.byType(TaskMark)), findsOneWidget);
    final event = find.widgetWithText(EventBlock, 'Call Grandma');
    expect(find.descendant(of: event, matching: find.byType(TaskMark)), findsNothing);
  });

  testWidgets('a task with a time is at its hour', (tester) async {
    await openDemo(tester, computerSize);
    final task = find.widgetWithText(EventBlock, _timedTask);

    expect(find.descendant(of: find.byType(TimeGrid), matching: task), findsOneWidget);
    expect(tester.widget<EventBlock>(task).entry.start.hour, 21);
  });

  testWidgets('the month has them too, with one mark each', (tester) async {
    await openDemo(tester, computerSize);
    await pickViewOnComputer(tester, 'Month');
    final month = find.byType(MonthGrid);
    final task = find.descendant(
      of: month,
      matching: find.widgetWithText(EventBlock, '8:00 Send the school form'),
    );

    expect(find.descendant(of: task, matching: find.byType(TaskMark)), findsOneWidget);
  });

  testWidgets('a tap shows the title, and what can be done with it', (tester) async {
    await openDemo(tester, computerSize);
    await tapOn(tester, find.text(_timedTask));

    expect(find.text('Friday 25 December 2026, 9:30 pm'), findsOneWidget);
    expect(find.text('Open in Kevin Tasks'), findsOneWidget);
    expect(find.text('Mark completed'), findsOneWidget);
    expect(find.byTooltip('Edit'), findsNothing);
    expect(find.byTooltip('Delete'), findsNothing);
  });

  testWidgets('the phone opens the other app', (tester) async {
    final calls = _answerForAndroid(isOpened: true);
    await openDemo(tester, phoneSize);
    await tapOn(tester, find.text(_untimedTask));
    await tapOn(tester, find.text('Open in Kevin Tasks'));

    expect(calls, [
      {'website': null},
    ]);
    expect(find.text("Kevin Tasks isn't on this device."), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('it says so when there is no other app', (tester) async {
    _answerForAndroid(isOpened: false);
    await openDemo(tester, phoneSize);
    await tapOn(tester, find.text(_untimedTask));
    await tapOn(tester, find.text('Open in Kevin Tasks'));

    expect(find.text("Kevin Tasks isn't on this device."), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('the switch in the list hides them and shows them again', (tester) async {
    await openDemo(tester, computerSize);
    await tapOn(tester, find.text('Tasks'));
    expect(find.text(_untimedTask), findsNothing);
    expect(find.text('Call Grandma'), findsOneWidget);

    await tapOn(tester, find.text('Tasks'));
    expect(find.text(_untimedTask), findsOneWidget);
  });

  testWidgets('a mouse moves a task, and Undo moves it back', (tester) async {
    await openDemo(tester, computerSize);
    final task = find.text(_timedTask);
    // It is late in the day, below the hours that show at first.
    await tester.ensureVisible(task);
    await tester.pumpAndSettle();
    final place = tester.getCenter(task);
    await _dragWithMouse(tester, task, const Offset(0, -2 * hourHeight));

    expect(_entryOf(tester, _timedTask).start.hour, 19);
    await tapOn(tester, find.text('Undo'));
    expect(tester.getCenter(task), place);
  });

  testWidgets('a task without a time goes to another day and still has none', (tester) async {
    await openDemo(tester, computerSize);
    await pickViewOnComputer(tester, 'Month');
    final day = _entryOf(tester, _untimedTask).start;
    await _dragWithMouse(tester, find.text(_untimedTask), const Offset(-160, 0));

    final moved = _entryOf(tester, _untimedTask);
    expect(moved.start, day.subtract(const Duration(days: 1)));
    expect(moved.instance.allDay, isTrue);
  });

  testWidgets('a completed task goes away, and comes back with Undo', (tester) async {
    await openDemo(tester, phoneSize);
    await tapOn(tester, find.text(_untimedTask));
    await tapOn(tester, find.text('Mark completed'));
    expect(find.text(_untimedTask), findsNothing);

    await tapOn(tester, find.text('Undo'));
    expect(find.text(_untimedTask), findsOneWidget);
  });

  testWidgets('a task gets another day', (tester) async {
    await openDemo(tester, computerSize);
    await tapOn(tester, find.text(_timedTask));
    await tapOn(tester, find.text('Reschedule'));
    await tapOn(tester, find.text('Change day…'));
    await tapOn(tester, find.text('24').last);
    await tapOn(tester, find.text('OK'));

    expect(_entryOf(tester, _timedTask).start, DateTime.utc(2026, 12, 24, 21, 30));
  });

  testWidgets('a task can lose its time and get one again', (tester) async {
    await openDemo(tester, computerSize);
    await tapOn(tester, find.text(_timedTask));
    await tapOn(tester, find.text('Reschedule'));
    await tapOn(tester, find.text('Remove the time'));
    expect(_entryOf(tester, _timedTask).instance.allDay, isTrue);

    await tapOn(tester, find.text(_timedTask));
    await tapOn(tester, find.text('Reschedule'));
    await tapOn(tester, find.text('Add a time…'));
    await tapOn(tester, find.text('OK'));
    // The next half hour after the 12:10 of the test.
    expect(_entryOf(tester, _timedTask).start, DateTime.utc(2026, 12, 25, 12, 30));
  });

  testWidgets('a click on the grid can make a task', (tester) async {
    await openDemo(tester, computerSize);
    await tester.tapAt(tester.getRect(find.byType(TimeGrid)).center);
    await tester.pumpAndSettle();
    await tapOn(tester, find.text('Task'));
    expect(find.text('More options'), findsNothing);
    await tester.enterText(find.byType(TextField), 'Buy stamps');
    await tapOn(tester, find.text('Save'));

    expect(find.byType(QuickCreate), findsNothing);
    final added = _entryOf(tester, 'Buy stamps');
    expect((added.isTask, added.instance.allDay), (true, false));
  });

  testWidgets('a task needs a title', (tester) async {
    await openDemo(tester, computerSize);
    await tester.tapAt(tester.getRect(find.byType(TimeGrid)).center);
    await tester.pumpAndSettle();
    await tapOn(tester, find.text('Task'));
    await tapOn(tester, find.text('Save'));

    expect(find.text('Give the task a title.'), findsOneWidget);
    expect(find.byType(QuickCreate), findsOneWidget);
  });

  testWidgets('the create button of a phone can make a task without a time', (tester) async {
    await openDemo(tester, phoneSize);
    await tapOn(tester, find.byTooltip('Create event'));
    await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Buy stamps');
    await tapOn(tester, find.text('Task'));
    expect(find.byType(EventEditor), findsNothing);
    await tapOn(tester, find.byTooltip('Remove the time'));
    await tapOn(tester, find.text('Save'));

    final added = _entryOf(tester, 'Buy stamps');
    expect((added.isTask, added.instance.allDay), (true, true));
  });

  testWidgets('no task is offered while they are hidden', (tester) async {
    await openDemo(tester, computerSize);
    await tapOn(tester, find.text('Tasks'));
    await tester.tapAt(tester.getRect(find.byType(TimeGrid)).center);
    await tester.pumpAndSettle();

    expect(find.byType(QuickCreate), findsOneWidget);
    expect(find.text('Task'), findsNothing);
  });

  testWidgets('Kevin Tasks on the phone hears of a change and of its Undo', (tester) async {
    final methods = <String>[];
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(platformChannel, (call) async {
      methods.add(call.method);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(platformChannel, null));
    await openDemo(tester, phoneSize);
    await tapOn(tester, find.text(_untimedTask));
    await tapOn(tester, find.text('Mark completed'));
    expect(methods.where((method) => method == 'tellKevinTasks'), hasLength(1));

    await tapOn(tester, find.text('Undo'));
    expect(methods.where((method) => method == 'tellKevinTasks'), hasLength(2));
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}

Future<void> _dragWithMouse(WidgetTester tester, Finder finder, Offset by) async {
  final mouse = await tester.startGesture(tester.getCenter(finder), kind: PointerDeviceKind.mouse);
  await mouse.moveBy(by / 2);
  await tester.pump();
  await mouse.moveBy(by / 2);
  await tester.pump();
  await mouse.up();
  await tester.pumpAndSettle();
}

/// What the block with this title shows.
CalendarEntry _entryOf(WidgetTester tester, String title) =>
    tester.widget<EventBlock>(find.widgetWithText(EventBlock, title)).entry;
