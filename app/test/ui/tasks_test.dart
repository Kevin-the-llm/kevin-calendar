import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/platform/channel.dart';
import 'package:kevincalendar/ui/all_day_row.dart';
import 'package:kevincalendar/ui/event_block.dart';
import 'package:kevincalendar/ui/month_grid.dart';
import 'package:kevincalendar/ui/task_mark.dart';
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

  testWidgets('a tap shows the title, and nothing to edit it with', (tester) async {
    await openDemo(tester, computerSize);
    await tapOn(tester, find.text(_timedTask));

    expect(find.text('Friday 25 December 2026, 9:30 pm'), findsOneWidget);
    expect(find.text('Open in Kevin Tasks'), findsOneWidget);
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

  testWidgets('a task is marked as done, and Undo opens it again', (tester) async {
    await openDemo(tester, phoneSize);
    await tapOn(tester, find.text(_untimedTask));
    await tapOn(tester, find.text('Mark as done'));
    expect(find.text(_untimedTask), findsNothing);

    await tapOn(tester, find.text('Undo'));
    expect(find.text(_untimedTask), findsOneWidget);
  });

  testWidgets('a new task keeps the title that was typed for an event', (tester) async {
    await openDemo(tester, phoneSize);
    await tapOn(tester, find.byTooltip('Create event'));
    await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Buy stamps');
    await tapOn(tester, find.text('Task'));
    expect(find.text('New task'), findsOneWidget);
    await tapOn(tester, find.text('All day'));
    await tapOn(tester, find.text('Save'));

    await tapOn(tester, find.text('Buy stamps'));
    expect(find.text('Open in Kevin Tasks'), findsOneWidget);
  });

  testWidgets('a task without a title is not saved', (tester) async {
    await openDemo(tester, phoneSize);
    await tapOn(tester, find.byTooltip('Create event'));
    await tapOn(tester, find.text('Task'));
    await tapOn(tester, find.text('Save'));

    expect(find.text('New task'), findsOneWidget);
    expect(find.text('Give the task a title first.'), findsOneWidget);
  });

  testWidgets('a task can not be dragged', (tester) async {
    await openDemo(tester, computerSize);
    final task = find.text(_timedTask);
    final place = tester.getCenter(task);
    await tester.drag(task, const Offset(0, -112), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();

    expect(tester.getCenter(find.text(_timedTask)), place);
    expect(find.text('Event moved'), findsNothing);
  });
}
