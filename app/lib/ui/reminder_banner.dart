import 'package:material_ui/material_ui.dart';

import '../platform/reminder_watch.dart';
import 'look.dart';

/// The reminders that an open page shows itself, one under the other.
class ReminderBanner extends StatelessWidget {
  const ReminderBanner({super.key, required this.ringer});

  final PageRinger ringer;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: ringer,
    builder: (context, _) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [for (final reminder in ringer.shown) _buildReminder(context, reminder)],
    ),
  );

  Widget _buildReminder(BuildContext context, PlannedReminder reminder) {
    final ink = context.palette.tintInk;
    return Semantics(
      liveRegion: true,
      child: Container(
        decoration: BoxDecoration(
          color: context.palette.tint,
          border: Border(bottom: BorderSide(color: context.palette.edge)),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Row(
          spacing: 12,
          children: [
            Icon(Icons.notifications_none, size: 20, color: ink),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    reminder.title,
                    style: TextStyle(color: ink, fontWeight: FontWeight.w800),
                  ),
                  Text(reminder.text, style: TextStyle(color: ink)),
                ],
              ),
            ),
            TextButton(onPressed: () => ringer.snooze(reminder), child: const Text('Snooze')),
            TextButton(onPressed: () => ringer.dismiss(reminder), child: const Text('Dismiss')),
          ],
        ),
      ),
    );
  }
}
