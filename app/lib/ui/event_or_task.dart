import 'package:material_ui/material_ui.dart';

/// Chooses what is new: an event here, or a task in Kevin Tasks.
class EventOrTask extends StatelessWidget {
  const EventOrTask({super.key, required this.isTask, required this.onChanged});

  final bool isTask;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
    child: SegmentedButton<bool>(
      showSelectedIcon: false,
      segments: const [
        ButtonSegment(value: false, label: Text('Event')),
        ButtonSegment(value: true, label: Text('Task')),
      ],
      selected: {isTask},
      onSelectionChanged: (selected) => onChanged(selected.single),
    ),
  );
}
