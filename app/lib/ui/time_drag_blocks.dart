// What a drag draws over the hours: the event where it would go, and handles.
import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import '../data/days.dart';
import 'dates.dart';
import 'event_colours.dart';
import 'look.dart';
import 'time_drag.dart';

/// What the day columns tell the grid about dragging.
class DragCallbacks {
  const DragCallbacks({
    required this.onStart,
    required this.onMove,
    required this.onDrop,
    required this.onLetGo,
  });

  /// The entry is null for a new event. The day is the column's, and the offset
  /// is on the screen.
  final void Function(CalendarEntry?, DragPart, DateTime day, Offset, {required bool byFinger})
  onStart;
  final ValueChanged<Offset> onMove;
  final VoidCallback onDrop;

  /// Takes the handles away.
  final VoidCallback onLetGo;
}

/// What is dragged, at the times where it would go.
class DraggedBlock extends StatelessWidget {
  const DraggedBlock({super.key, required this.drag, required this.days, required this.timeWords});

  final TimeDrag drag;
  final List<DateTime> days;
  final TimeWords timeWords;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: LayoutBuilder(
      builder: (context, constraints) {
        final columnWidth = constraints.maxWidth / days.length;
        return Stack(
          children: [
            for (final (column, day) in days.indexed)
              if (_isOn(day))
                Positioned(
                  left: column * columnWidth + 3,
                  width: columnWidth - 6,
                  top: heightOf(_within(drag.start.difference(day))) + 1,
                  bottom: constraints.maxHeight - heightOf(_within(drag.end.difference(day))) + 1,
                  child: _buildBlock(context),
                ),
          ],
        );
      },
    ),
  );

  bool _isOn(DateTime day) => drag.start.isBefore(addDays(day, 1)) && drag.end.isAfter(day);

  /// Cuts a time off at the start and the end of the day.
  Duration _within(Duration time) {
    if (time < Duration.zero) return Duration.zero;
    return time > oneDay ? oneDay : time;
  }

  Widget _buildBlock(BuildContext context) {
    final entry = drag.entry;
    final palette = context.palette;
    final colours = entry == null ? null : eventColours(context, entry.colour);
    return Material(
      color: colours?.fill ?? palette.tint,
      elevation: 4,
      borderRadius: BorderRadius.circular(8),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
        child: SingleChildScrollView(
          physics: const NeverScrollableScrollPhysics(),
          child: DefaultTextStyle.merge(
            style: TextStyle(color: colours?.text ?? palette.tintInk, fontSize: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(timeWords.range(drag.start, drag.end), maxLines: 1),
                Text(
                  entry?.title ?? 'New event',
                  maxLines: 1,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The handles on the edges of an event that was picked.
class DragHandles extends StatelessWidget {
  const DragHandles({super.key, required this.entry, required this.days, required this.drags});

  final CalendarEntry entry;
  final List<DateTime> days;
  final DragCallbacks drags;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final columnWidth = constraints.maxWidth / days.length;
      return Stack(
        clipBehavior: Clip.none,
        children: [
          // Apart, so that both can be grabbed on a short event.
          _buildHandle(context, DragPart.start, dayOf(entry.start), columnWidth, 0.25),
          _buildHandle(context, DragPart.end, _lastDay(), columnWidth, 0.75),
        ],
      );
    },
  );

  /// The day whose column holds the end. Midnight is the bottom of the day
  /// before, not the top of the next one.
  DateTime _lastDay() {
    final endsAtMidnight = entry.end == dayOf(entry.end);
    if (endsAtMidnight && entry.end.isAfter(entry.start)) return addDays(entry.end, -1);
    return dayOf(entry.end);
  }

  /// [across] is how far into the column it is, from 0 to 1.
  Widget _buildHandle(
    BuildContext context,
    DragPart part,
    DateTime day,
    double columnWidth,
    double across,
  ) {
    final time = part == DragPart.start ? entry.start : entry.end;
    final column = days.indexOf(day);
    if (column == -1) return const SizedBox.shrink();
    return Positioned(
      left: (column + across) * columnWidth - DragHandle.size / 2,
      top: heightOf(time.difference(day)) - DragHandle.size / 2,
      child: DragHandle(
        colour: eventColours(context, entry.colour).fill,
        onStart: (position) => drags.onStart(entry, part, day, position, byFinger: true),
        onMove: drags.onMove,
        onDrop: drags.onDrop,
      ),
    );
  }
}
