import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import '../data/models.dart';
import '../platform/kevin_tasks.dart';
import 'dates.dart';
import 'event_colours.dart';
import 'event_editor.dart';
import 'look.dart';
import 'task_changes.dart';
import 'task_mark.dart';

/// A task from Kevin Tasks, to finish or to move. The rest of it is over there.
class TaskDetails extends StatelessWidget {
  const TaskDetails({super.key, required this.data, required this.entry});

  final CalendarData data;
  final CalendarEntry entry;

  Future<void> _open(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final isOpened = await openKevinTasks(data.tasksWebsite);
    if (isOpened) return;
    messenger.showSnackBar(const SnackBar(content: Text("Kevin Tasks isn't on this device.")));
  }

  /// Closes this and makes a change, over the screen behind it.
  void _change(
    BuildContext context,
    Future<void> Function(BuildContext context, DayTask task) change,
  ) {
    final navigator = Navigator.of(context);
    navigator.pop();
    change(navigator.context, entry.task!);
  }

  Widget _buildFinish(BuildContext context) => FilledButton.icon(
    onPressed: () => _change(context, (screen, task) => finishTask(screen, data, task)),
    icon: const Icon(Icons.check, size: 18),
    label: const Text('Mark completed'),
  );

  Widget _buildReschedule(BuildContext context) {
    final hasTime = entry.task!.time != null;
    final suggested = hasTime ? entry.start : nextHalfHour(data, data.today);
    return MenuAnchor(
      menuChildren: [
        MenuItemButton(
          onPressed: () => _change(context, (screen, task) => askTaskDay(screen, data, task)),
          child: const Text('Change day…'),
        ),
        MenuItemButton(
          onPressed: () =>
              _change(context, (screen, task) => askTaskTime(screen, data, task, suggested)),
          child: Text(hasTime ? 'Change time…' : 'Add a time…'),
        ),
        if (hasTime)
          MenuItemButton(
            onPressed: () =>
                _change(context, (screen, task) => moveTask(screen, data, task, task.day, null)),
            child: const Text('Remove the time'),
          ),
      ],
      builder: (context, menu, _) => OutlinedButton.icon(
        onPressed: () => menu.isOpen ? menu.close() : menu.open(),
        icon: const Icon(Icons.schedule, size: 18),
        label: const Text('Reschedule'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final timeWords = TimeWords.of(data.settings.timeFormat);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 8, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: IconButton(
              tooltip: 'Close',
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 18,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 6, left: 2),
                child: TaskMark(size: 16, colour: eventColours(context, entry.colour).fill),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SelectableText(
                      entry.title,
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      timeWords.entryDayAndTime(entry),
                      style: TextStyle(fontSize: 15, color: context.palette.soft),
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (entry.canMove) ...[_buildFinish(context), _buildReschedule(context)],
                        OutlinedButton.icon(
                          onPressed: () => _open(context),
                          icon: const Icon(Icons.open_in_new, size: 18),
                          label: const Text('Open in Kevin Tasks'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
