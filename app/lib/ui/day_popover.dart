import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import '../data/days.dart';
import 'dates.dart';
import 'event_block.dart';
import 'popover.dart';
import 'schedule_list.dart';

/// Shows everything on [day] next to [place], for a day in the month view that
/// has no room for it.
Future<void> showDayPopover(
  BuildContext context,
  CalendarData data,
  DateTime day,
  Rect place, {
  required OpenEntry onOpen,
}) => showPopover(
  context,
  place,
  (context) => SingleChildScrollView(
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        Text(fullDay(day), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        const SizedBox(height: 2),
        for (final entry in data.entriesBetween(day, addDays(day, 1)))
          EntryCard(
            entry: entry,
            timeWords: TimeWords.of(data.settings.timeFormat),
            onOpen: (entry, entryPlace) {
              Navigator.of(context).pop();
              onOpen(entry, entryPlace);
            },
          ),
      ],
    ),
  ),
);
