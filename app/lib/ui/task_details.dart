import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import '../platform/kevin_tasks.dart';
import 'dates.dart';
import 'event_colours.dart';
import 'look.dart';
import 'task_mark.dart';

/// A task from Kevin Tasks, to look at. It can only be changed over there.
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
                    OutlinedButton.icon(
                      onPressed: () => _open(context),
                      icon: const Icon(Icons.open_in_new, size: 18),
                      label: const Text('Open in Kevin Tasks'),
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
