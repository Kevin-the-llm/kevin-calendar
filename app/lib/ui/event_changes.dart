// Moving and deleting an event from where it is shown, with an Undo.
import 'package:material_ui/material_ui.dart';

import '../data/calendar_api.dart';
import '../data/calendar_data.dart';
import '../data/models.dart';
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
  _offerUndo(context, covers == RepeatScope.one ? 'Event moved' : 'Events moved', undo);
}

/// Deletes what [instance] shows, after a question when it repeats. Returns
/// false when it is still there. [context] is of a screen that stays.
Future<bool> deleteEntry(BuildContext context, CalendarData data, Instance instance) async {
  final covers = await _askWhatItCovers(
    context,
    instance,
    title: 'Delete repeating event',
    action: 'Delete',
  );
  if (covers == null || !context.mounted) return false;
  final undo = await callHome(context, () => data.deleteEvent(instance, covers: covers));
  if (undo == null || !context.mounted) return false;
  _offerUndo(context, covers == RepeatScope.one ? 'Event deleted' : 'Events deleted', undo);
  return true;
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

void _offerUndo(BuildContext context, String message, Future<void> Function() undo) {
  showUndo(ScaffoldMessenger.of(context), message, () async {
    if (context.mounted) await callHome(context, undo);
  });
}
