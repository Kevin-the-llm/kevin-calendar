// Finishing and moving a task from Kevin Tasks, with an Undo.
import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import '../data/days.dart';
import '../data/models.dart';
import '../platform/kevin_tasks.dart';
import 'event_changes.dart';
import 'pickers.dart';
import 'widgets.dart';

/// Moves [task] to [day], at a [time] like "18:00" or at none. [context] is of a screen
/// that stays, here and below.
Future<void> moveTask(
  BuildContext context,
  CalendarData data,
  DayTask task,
  DateTime day,
  String? time,
) => _changeAndOfferUndo(context, 'Task moved', () => data.moveTask(task, day, time));

Future<void> finishTask(BuildContext context, CalendarData data, DayTask task) =>
    _changeAndOfferUndo(context, 'Task completed', () => data.finishTask(task));

/// Makes a [change], which returns what undoes it.
Future<void> _changeAndOfferUndo(
  BuildContext context,
  String message,
  Future<Future<void> Function()> Function() change,
) async {
  final undo = await callHome(context, change);
  if (undo == null) return;
  tellKevinTasks();
  if (!context.mounted) return;
  offerUndo(context, message, () async {
    await undo();
    tellKevinTasks();
  });
}

/// Asks for another day, and moves [task] there.
Future<void> askTaskDay(BuildContext context, CalendarData data, DayTask task) async {
  final day = await pickDay(context, task.day, data);
  if (day == null || !context.mounted) return;
  await moveTask(context, data, task, day, task.time);
}

/// Asks for a time, and gives it to [task]. The question starts at [suggested].
Future<void> askTaskTime(
  BuildContext context,
  CalendarData data,
  DayTask task,
  DateTime suggested,
) async {
  final time = await pickTime(context, suggested, data);
  if (time == null || !context.mounted) return;
  await moveTask(context, data, task, task.day, writeTimeOfDay(task.day.add(time)));
}
