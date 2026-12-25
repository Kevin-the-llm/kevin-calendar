// Dragging an event to another day, in the month and in the row of all-day
// events.
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import 'event_colours.dart';
import 'look.dart';
import 'time_drag.dart';

class _DraggedEntry {
  _DraggedEntry(this.entry, this.days);

  final CalendarEntry entry;

  /// The days that its block covers.
  final List<DateTime> days;

  /// The day that it was taken by, so that a long event doesn't jump.
  late DateTime grabbedDay = days.first;
}

/// Lets [child], the block of [entry], be dragged onto a [DropDays], unless the
/// person can't change it.
class DayDraggable extends StatelessWidget {
  const DayDraggable({super.key, required this.entry, required this.days, required this.child});

  final CalendarEntry entry;

  /// The days that the block covers.
  final List<DateTime> days;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!entry.canChange) return child;
    final dragged = _DraggedEntry(entry, days);
    final feedback = _DraggedLabel(entry: entry);
    final paleChild = Opacity(opacity: 0.4, child: child);
    return _MouseDraggable(
      data: dragged,
      dragAnchorStrategy: _grab,
      feedback: feedback,
      childWhenDragging: paleChild,
      child: LongPressDraggable<_DraggedEntry>(
        data: dragged,
        dragAnchorStrategy: _grab,
        feedback: feedback,
        childWhenDragging: paleChild,
        child: child,
      ),
    );
  }

  /// Notes the day under the pointer. Returns where the label hangs on it.
  static Offset _grab(Draggable<Object> draggable, BuildContext context, Offset position) {
    final dragged = draggable.data! as _DraggedEntry;
    final block = context.findRenderObject()! as RenderBox;
    final dayWidth = block.size.width / dragged.days.length;
    final column = block.globalToLocal(position).dx ~/ dayWidth;
    dragged.grabbedDay = dragged.days[column.clamp(0, dragged.days.length - 1)];
    return const Offset(16, 16);
  }
}

/// Leaves fingers alone: they scroll, and drag after a long press.
class _MouseDraggable extends Draggable<_DraggedEntry> {
  const _MouseDraggable({
    required super.data,
    required super.dragAnchorStrategy,
    required super.feedback,
    required super.childWhenDragging,
    required super.child,
  });

  @override
  MultiDragGestureRecognizer createRecognizer(GestureMultiDragStartCallback onStart) =>
      ImmediateMultiDragGestureRecognizer(supportedDevices: {PointerDeviceKind.mouse})
        ..onStart = onStart;
}

/// The title that follows the pointer.
class _DraggedLabel extends StatelessWidget {
  const _DraggedLabel({required this.entry});

  final CalendarEntry entry;

  @override
  Widget build(BuildContext context) {
    final colours = eventColours(context, entry.colour);
    return Material(
      color: colours.fill,
      elevation: 6,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 180),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Text(
          entry.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: colours.text),
        ),
      ),
    );
  }
}

/// Lies over a row of [days], and takes the events that are dropped on them. It
/// lets every tap through.
class DropDays extends StatelessWidget {
  const DropDays({super.key, required this.days, required this.onMove});

  final List<DateTime> days;
  final MoveEntry onMove;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final day in days)
        Expanded(
          child: DragTarget<_DraggedEntry>(
            onAcceptWithDetails: (details) => _drop(details.data, day),
            builder: (context, dragged, _) => IgnorePointer(
              child: ColoredBox(
                color: dragged.isEmpty
                    ? Colors.transparent
                    : context.palette.accent.withValues(alpha: 0.16),
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
    ],
  );

  void _drop(_DraggedEntry dragged, DateTime day) {
    final shift = day.difference(dragged.grabbedDay);
    if (shift == Duration.zero) return;
    final entry = dragged.entry;
    onMove(entry, entry.start.add(shift), entry.end.add(shift));
  }
}
