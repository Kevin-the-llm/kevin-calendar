import 'package:material_ui/material_ui.dart';

/// What a person can make: an event, a task in Kevin Tasks, or a birthday.
enum NewKind {
  event('Event'),
  task('Task'),
  birthday('Birthday');

  const NewKind(this.label);

  final String label;
}

/// Chooses what is new.
class NewKindPicker extends StatelessWidget {
  const NewKindPicker({
    super.key,
    required this.picked,
    required this.offersTask,
    required this.onChanged,
  });

  final NewKind picked;
  final bool offersTask;
  final ValueChanged<NewKind> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
    child: SegmentedButton<NewKind>(
      showSelectedIcon: false,
      segments: [
        for (final kind in NewKind.values)
          if (kind != NewKind.task || offersTask)
            ButtonSegment(value: kind, label: Text(kind.label)),
      ],
      selected: {picked},
      onSelectionChanged: (selected) => onChanged(selected.single),
    ),
  );
}
