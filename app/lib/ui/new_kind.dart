// What a person can make: an event or a task.
import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import 'event_editor.dart';
import 'task_editor.dart';

enum NewKind {
  event('Event'),
  task('Task');

  const NewKind(this.label);

  final String label;

  /// The kinds that this home knows.
  static List<NewKind> choices(CalendarData data) => [event, if (data.hasTasks) task];
}

/// Lets the person pick what they make. Nothing when there is no choice.
class NewKindPicker extends StatelessWidget {
  const NewKindPicker({super.key, required this.data, required this.kind, required this.onPicked});

  final CalendarData data;

  /// What they make now.
  final NewKind kind;
  final ValueChanged<NewKind> onPicked;

  @override
  Widget build(BuildContext context) {
    final choices = NewKind.choices(data);
    if (choices.length < 2) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Align(
        alignment: Alignment.centerLeft,
        child: SegmentedButton<NewKind>(
          showSelectedIcon: false,
          segments: [
            for (final choice in choices) ButtonSegment(value: choice, label: Text(choice.label)),
          ],
          selected: {kind},
          onSelectionChanged: (picked) => onPicked(picked.single),
        ),
      ),
    );
  }
}

/// Opens the page for a new [kind] in place of the page or the card of [context].
/// What was typed comes along.
void openOtherKind(
  BuildContext context,
  CalendarData data,
  NewKind kind, {
  required String title,
  required DateTime start,
  required bool allDay,
}) {
  final navigator = Navigator.of(context);
  navigator.pop();
  switch (kind) {
    case NewKind.event:
      final draft = newDraft(data, start, allDay: allDay)..title = title;
      openEditor(navigator.context, data, draft);
    case NewKind.task:
      openTaskEditor(navigator.context, data, title: title, start: start, allDay: allDay);
  }
}
