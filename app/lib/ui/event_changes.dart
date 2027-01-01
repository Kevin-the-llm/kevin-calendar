// Moving and deleting an event from where it is shown, with an Undo.
import 'package:material_ui/material_ui.dart';

import '../data/calendar_api.dart';
import '../data/calendar_data.dart';
import '../data/days.dart';
import '../data/models.dart';
import 'invitations.dart';
import 'pickers.dart';
import 'repeat_picker.dart';
import 'widgets.dart';

/// Moves [entry] to new times, after a question when it repeats.
Future<void> moveEntry(
  BuildContext context,
  CalendarData data,
  CalendarEntry entry,
  DateTime start,
  DateTime end,
) async {
  final startBy = start.difference(entry.start);
  final choices = await callHome(
    context,
    () => data.listScopesForMove(entry.instance, startBy: startBy),
  );
  if (choices == null || !context.mounted) return;
  final covers = await _askWhatItCovers(
    context,
    entry.instance,
    title: 'Move repeating event',
    action: 'Move',
    choices: choices,
  );
  if (covers == null || !context.mounted) return;
  final undo = await callHome(
    context,
    () => data.moveEvent(
      entry.instance,
      startBy: startBy,
      endBy: end.difference(entry.end),
      covers: covers,
    ),
  );
  if (undo == null || !context.mounted) return;
  _offerUndo(context, data, covers == RepeatScope.one ? 'Event moved' : 'Events moved', undo);
  await offerToTellGuests(context, data);
}

/// Asks for a new day and time, and moves [entry] there. For who can't drag.
/// [context] is of a screen that stays.
Future<void> askAndMove(BuildContext context, CalendarData data, CalendarEntry entry) async {
  final day = await pickDay(context, dayOf(entry.start), data);
  if (day == null || !context.mounted) return;
  var start = day;
  if (!entry.instance.allDay) {
    final time = await pickTime(context, entry.start, data);
    if (time == null || !context.mounted) return;
    start = day.add(time);
  }
  final length = entry.end.difference(entry.start);
  await moveEntry(context, data, entry, start, start.add(length));
}

/// Asks when [entry] ends, and changes that. [context] is of a screen that stays.
Future<void> askAndChangeLength(
  BuildContext context,
  CalendarData data,
  CalendarEntry entry,
) async {
  final end = await _askForEnd(context, data, entry);
  if (end == null || !context.mounted) return;
  if (!end.isAfter(entry.start)) {
    showMessage(context, 'It has to end after it starts.');
    return;
  }
  await moveEntry(context, data, entry, entry.start, end);
}

Future<DateTime?> _askForEnd(BuildContext context, CalendarData data, CalendarEntry entry) async {
  if (entry.instance.allDay) {
    final lastDay = await pickDay(context, addDays(entry.end, -1), data);
    return lastDay == null ? null : addDays(lastDay, 1);
  }
  final time = await pickTime(context, entry.end, data);
  return time == null ? null : endAtTime(entry.start, entry.end, time);
}

/// Deletes what [instance] shows, after a question when it repeats. Returns
/// false when it is still there. [context] is of a screen that stays.
Future<bool> deleteEntry(BuildContext context, CalendarData data, Instance instance) async {
  // Every year of a birthday goes together.
  final covers = instance.isBirthday
      ? RepeatScope.all
      : await _askWhatItCovers(
          context,
          instance,
          title: 'Delete repeating event',
          action: 'Delete',
        );
  if (covers == null || !context.mounted) return false;
  final undo = await callHome(context, () => data.deleteEvent(instance, covers: covers));
  if (undo == null || !context.mounted) return false;
  _offerUndo(context, data, _deletedWords(instance, covers), undo);
  await offerToTellGuests(context, data);
  return true;
}

String _deletedWords(Instance instance, RepeatScope covers) {
  if (instance.isBirthday) return 'Birthday deleted';
  return covers == RepeatScope.one ? 'Event deleted' : 'Events deleted';
}

/// Null when the person goes back.
Future<RepeatScope?> _askWhatItCovers(
  BuildContext context,
  Instance instance, {
  required String title,
  required String action,
  List<RepeatScope> choices = RepeatScope.values,
}) async {
  if (instance.seriesId == null || choices.length == 1) return RepeatScope.one;
  return askRepeatScope(context, title: title, action: action, choices: choices);
}

/// Says that something was done, with an Undo that says why when it fails.
void offerUndo(BuildContext context, String message, Future<void> Function() undo) {
  showUndo(ScaffoldMessenger.of(context), message, () async {
    if (context.mounted) await callHome(context, undo);
  });
}

/// An Undo that brings back what the guests know already, or asks to tell them.
void _offerUndo(
  BuildContext context,
  CalendarData data,
  String message,
  Future<void> Function() undo,
) {
  offerUndo(context, message, () async {
    await undo();
    if (context.mounted) await offerToTellGuests(context, data);
  });
}
