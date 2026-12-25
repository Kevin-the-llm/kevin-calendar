// Dragging over the hours of the day and week views: an event, one of its
// edges, or the place for a new event.
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import '../data/days.dart';

/// Called with an event and its new times.
typedef MoveEntry = Future<void> Function(CalendarEntry entry, DateTime start, DateTime end);

/// An hour is this high in the day and week views.
const hourHeight = 56.0;

/// How far down from midnight a time is.
double heightOf(Duration time) => time.inMinutes / Duration.minutesPerHour * hourHeight;

/// A drag goes in steps of this many minutes.
const _stepMinutes = 15;
const _step = Duration(minutes: _stepMinutes);

/// A new event starts on the half hour until the pointer moves.
const newEventStepMinutes = 30;

/// What moves: all of the event, or one of its edges.
enum DragPart { whole, start, end }

/// A drag that is going on, and the times that it would give.
class TimeDrag {
  /// Drags [entry], which was grabbed at the time [_grabbedAt] in the column
  /// of [_day].
  TimeDrag.of(CalendarEntry this.entry, this.part, this._day, this._grabbedAt)
    : start = entry.start,
      end = entry.end;

  /// Makes room for a new event. It has [length] until the pointer moves.
  TimeDrag.forNew(this._day, this._grabbedAt, Duration length)
    : entry = null,
      part = DragPart.end,
      start = _floor(_grabbedAt, newEventStepMinutes),
      end = _floor(_grabbedAt, newEventStepMinutes).add(length);

  /// Null for a new event.
  final CalendarEntry? entry;
  final DragPart part;

  /// Not always the day of [_grabbedAt], which is midnight at the bottom.
  final DateTime _day;
  final DateTime _grabbedAt;
  DateTime start, end;
  bool hasMoved = false;

  /// The day that the pointer has to stay on. Only a whole event changes days.
  DateTime? get onlyDay => part == DragPart.whole ? null : _day;

  /// Follows the pointer to [time].
  void moveTo(DateTime time) {
    final entry = this.entry;
    if (entry == null) {
      _stretchTo(time);
      return;
    }
    // Whole steps from where it was, so an event at 9:10 goes to 9:25.
    final steps = (time.difference(_grabbedAt).inMinutes / _stepMinutes).round();
    if (steps != 0) hasMoved = true;
    final shift = _step * steps;
    if (part != DragPart.end) start = entry.start.add(shift);
    if (part != DragPart.start) end = entry.end.add(shift);
    final isTooShort = end.difference(start) < _step;
    if (isTooShort && part == DragPart.start) start = end.subtract(_step);
    if (isTooShort && part == DragPart.end) end = start.add(_step);
  }

  /// Covers everything between where a new event began and [time].
  void _stretchTo(DateTime time) {
    final firstStep = _floor(_grabbedAt, _stepMinutes);
    final step = _floor(time, _stepMinutes);
    if (step == firstStep && !hasMoved) return;
    hasMoved = true;
    start = step.isBefore(firstStep) ? step : firstStep;
    end = (step.isBefore(firstStep) ? firstStep : step).add(_step);
    final nextDay = addDays(_day, 1);
    if (end.isAfter(nextDay)) end = nextDay;
  }
}

DateTime _floor(DateTime time, int minutes) {
  final sinceMidnight = time.difference(dayOf(time)).inMinutes;
  return dayOf(time).add(Duration(minutes: sinceMidnight ~/ minutes * minutes));
}

/// Something that can be dragged: at once with a mouse, and after a long press
/// with a finger, which otherwise scrolls.
class DragArea extends StatelessWidget {
  const DragArea({
    super.key,
    required this.onStart,
    required this.onMove,
    required this.onDrop,
    required this.child,
  });

  /// Called with the place in the [child] and on the screen.
  final void Function(Offset inChild, Offset onScreen, {required bool byFinger}) onStart;
  final ValueChanged<Offset> onMove;
  final VoidCallback onDrop;
  final Widget child;

  @override
  Widget build(BuildContext context) => RawGestureDetector(
    excludeFromSemantics: true,
    gestures: {
      PanGestureRecognizer: GestureRecognizerFactoryWithHandlers<PanGestureRecognizer>(
        () => PanGestureRecognizer(supportedDevices: {PointerDeviceKind.mouse}),
        (recognizer) => recognizer
          ..dragStartBehavior = DragStartBehavior.down
          ..onStart = (details) {
            onStart(details.localPosition, details.globalPosition, byFinger: false);
          }
          ..onUpdate = ((details) => onMove(details.globalPosition))
          ..onEnd = (_) => onDrop(),
      ),
      LongPressGestureRecognizer: GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
        () => LongPressGestureRecognizer(
          supportedDevices: {...PointerDeviceKind.values}..remove(PointerDeviceKind.mouse),
        ),
        (recognizer) => recognizer
          ..onLongPressStart = (details) {
            onStart(details.localPosition, details.globalPosition, byFinger: true);
          }
          ..onLongPressMoveUpdate = ((details) => onMove(details.globalPosition))
          ..onLongPressEnd = (_) => onDrop(),
      ),
    },
    child: child,
  );
}

/// A round handle on an edge of an event that was picked with a long press.
class DragHandle extends StatelessWidget {
  const DragHandle({
    super.key,
    required this.colour,
    required this.onStart,
    required this.onMove,
    required this.onDrop,
  });

  /// As wide and high as a finger needs.
  static const size = 44.0;

  final Color colour;
  final ValueChanged<Offset> onStart;
  final ValueChanged<Offset> onMove;
  final VoidCallback onDrop;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    excludeFromSemantics: true,
    dragStartBehavior: DragStartBehavior.down,
    onVerticalDragStart: (details) => onStart(details.globalPosition),
    onVerticalDragUpdate: (details) => onMove(details.globalPosition),
    onVerticalDragEnd: (_) => onDrop(),
    child: SizedBox.square(
      dimension: size,
      child: Center(
        child: Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            border: Border.all(color: colour, width: 3),
          ),
        ),
      ),
    ),
  );
}
