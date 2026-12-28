import 'package:material_ui/material_ui.dart';

/// The ring that tells a task from an event.
class TaskMark extends StatelessWidget {
  const TaskMark({super.key, required this.size, required this.colour});

  final double size;
  final Color colour;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      border: Border.all(color: colour, width: size < 12 ? 1.5 : 2),
    ),
  );
}
