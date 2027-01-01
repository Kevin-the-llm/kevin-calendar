// The day and week views, and the custom view of up to seven days: a column of
// hours for each day.
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import '../data/days.dart';
import '../data/models.dart';
import 'all_day_row.dart';
import 'dates.dart';
import 'day_heads.dart';
import 'empty_place.dart';
import 'entry_layout.dart';
import 'event_block.dart';
import 'look.dart';
import 'time_drag.dart';
import 'time_drag_blocks.dart';

const _hoursWidth = 56.0;

/// This near to the top or bottom of a block, a mouse changes its length.
const _edgeHeight = 7.0;

/// A lower block has no room for edges to grab.
const _lowestWithEdges = 24.0;

/// Where the grid is scrolled to at first.
const _firstHourShown = 7;

class TimeGrid extends StatefulWidget {
  const TimeGrid({
    super.key,
    required this.data,
    required this.settings,
    required this.days,
    required this.onOpen,
    required this.onCreate,
    required this.onMove,
    required this.createsOnTap,
  });

  final CalendarData data;
  final Settings settings;
  final List<DateTime> days;
  final OpenEntry onOpen;
  final CreateAt onCreate;
  final MoveEntry onMove;

  /// True makes a tap on an empty place create an event. False waits for a long
  /// press, because on a phone a tap is easily an accident.
  final bool createsOnTap;

  @override
  State<TimeGrid> createState() => _TimeGridState();
}

class _TimeGridState extends State<TimeGrid> {
  // A little further, so half a label is never cut off at the top.
  final _scroll = ScrollController(initialScrollOffset: _firstHourShown * hourHeight + 8);

  /// The columns of the days, to find the time under the pointer.
  final _columnsKey = GlobalKey();
  TimeDrag? _drag;

  /// Where the pointer was last, for when the hours scroll under it.
  Offset _pointer = Offset.zero;
  EdgeDraggingAutoScroller? _edgeScroller;

  /// The event with handles on its edges, after a long press.
  CalendarEntry? _picked;

  late final _drags = DragCallbacks(
    onStart: _startDrag,
    onMove: _moveDrag,
    onDrop: _dropDrag,
    onLetGo: () => setState(() => _picked = null),
  );

  RenderBox get _columnsBox => _columnsKey.currentContext!.findRenderObject()! as RenderBox;

  /// The time at a place on the screen, on [onlyDay] when that is given.
  DateTime _timeAt(Offset position, {DateTime? onlyDay}) {
    final box = _columnsBox;
    final inColumns = box.globalToLocal(position);
    final column = inColumns.dx * widget.days.length ~/ box.size.width;
    final day = onlyDay ?? widget.days[column.clamp(0, widget.days.length - 1)];
    final minutes = inColumns.dy / hourHeight * Duration.minutesPerHour;
    return day.add(Duration(minutes: minutes.round().clamp(0, Duration.minutesPerDay)));
  }

  /// [entry] is null for a new event.
  void _startDrag(
    CalendarEntry? entry,
    DragPart part,
    DateTime day,
    Offset position, {
    required bool byFinger,
  }) {
    if (byFinger) HapticFeedback.selectionClick();
    _pointer = position;
    final time = _timeAt(position, onlyDay: day);
    final length = Duration(minutes: widget.settings.eventLengthMinutes);
    setState(() {
      _picked = null;
      _drag = entry == null
          ? TimeDrag.forNew(day, time, length)
          : TimeDrag.of(entry, part, day, time);
    });
  }

  void _moveDrag(Offset position) {
    _pointer = position;
    _edgeScroller ??= EdgeDraggingAutoScroller(
      Scrollable.of(_columnsKey.currentContext!),
      onScrollViewScrolled: _followPointer,
      velocityScalar: 30,
    );
    _edgeScroller!.startAutoScrollIfNecessary(
      Rect.fromCenter(center: position, width: 1, height: hourHeight),
    );
    _followPointer();
  }

  void _followPointer() {
    final drag = _drag;
    if (drag == null) return;
    setState(() => drag.moveTo(_timeAt(_pointer, onlyDay: drag.onlyDay)));
  }

  /// Saves what was dragged. It stays where it was dropped until home has it.
  Future<void> _dropDrag() async {
    _edgeScroller?.stopAutoScroll();
    _edgeScroller = null;
    final drag = _drag;
    if (drag == null) return;
    final entry = drag.entry;
    if (entry == null) {
      final end = drag.hasMoved ? drag.end : null;
      await widget.onCreate(drag.start, _placeOf(drag), allDay: false, end: end);
    } else if (drag.hasMoved) {
      await widget.onMove(entry, drag.start, drag.end);
    } else if (entry.canChange) {
      _picked = entry;
    }
    if (mounted && _drag == drag) setState(() => _drag = null);
  }

  /// Where the first day of a drag is on the screen.
  Rect _placeOf(TimeDrag drag) {
    final box = _columnsBox;
    final columnWidth = box.size.width / widget.days.length;
    final day = dayOf(drag.start);
    final top = heightOf(drag.start.difference(day));
    return Rect.fromLTWH(
      widget.days.indexOf(day) * columnWidth,
      top,
      columnWidth,
      heightOf(drag.end.difference(day)) - top,
    ).shift(box.localToGlobal(Offset.zero));
  }

  @override
  void didUpdateWidget(TimeGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (listEquals(oldWidget.days, widget.days)) return;
    // Other days came under the pointer, so what it held is gone.
    _edgeScroller?.stopAutoScroll();
    _drag = null;
    _picked = null;
  }

  @override
  void dispose() {
    _edgeScroller?.stopAutoScroll();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final days = widget.days;
    final entries = widget.data.entriesBetween(days.first, addDays(days.last, 1));
    final timeWords = TimeWords.of(widget.settings.timeFormat);
    // The person's own hours are next to the days.
    final otherHours = widget.data.otherHoursOn(days.first).reversed.toList();
    final hoursWidth = (otherHours.length + 1) * _hoursWidth;
    final longEntries = entries.where((entry) => entry.isLong).toList();
    return Column(
      children: [
        DayHeads(
          days: days,
          today: widget.data.today,
          hoursWidth: hoursWidth,
          hourZones: [
            for (final (zone, _) in otherHours) zone,
            if (otherHours.isNotEmpty) widget.settings.timeZone,
          ],
          // A day view can start in the middle of a week.
          weekNumber: widget.settings.showWeekNumbers
              ? weekNumber(weekOf(days.first, widget.settings.weekStart))
              : null,
        ),
        AllDayRow(
          days: days,
          hoursWidth: hoursWidth,
          bars: placeBars(days, longEntries),
          timeWords: timeWords,
          onOpen: widget.onOpen,
          onCreate: widget.onCreate,
          onMove: widget.onMove,
          createsOnTap: widget.createsOnTap,
        ),
        Expanded(
          child: SingleChildScrollView(
            controller: _scroll,
            child: SizedBox(
              height: Duration.hoursPerDay * hourHeight,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (_, isAheadBy) in otherHours)
                    _HourLabels(timeWords: timeWords, isAheadBy: isAheadBy),
                  _HourLabels(timeWords: timeWords),
                  Expanded(
                    child: Stack(
                      key: _columnsKey,
                      clipBehavior: Clip.none,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final day in days)
                              Expanded(child: _buildColumn(day, entries, timeWords)),
                          ],
                        ),
                        if (_drag case final drag?)
                          Positioned.fill(
                            child: DraggedBlock(drag: drag, days: days, timeWords: timeWords),
                          ),
                        if (_picked case final picked?)
                          Positioned.fill(
                            child: DragHandles(entry: picked, days: days, drags: _drags),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildColumn(DateTime day, List<CalendarEntry> entries, TimeWords timeWords) => _DayColumn(
    day: day,
    placedEntries: placeInDay(day, entries),
    clockNow: widget.data.clockNow,
    dimsPastEvents: widget.settings.dimPastEvents,
    timeWords: timeWords,
    onOpen: widget.onOpen,
    onCreate: widget.onCreate,
    createsOnTap: widget.createsOnTap,
    drags: _drags,
    dragged: _drag?.entry,
  );
}

class _HourLabels extends StatelessWidget {
  const _HourLabels({required this.timeWords, this.isAheadBy = Duration.zero});

  final TimeWords timeWords;

  /// How far this zone's clocks are ahead of the person's own.
  final Duration isAheadBy;

  /// Like "2 pm", or "2:30 pm" for a zone that is half an hour off.
  String _labelOf(int hour) {
    final clockTime = DateTime.utc(2000, 1, 1, hour).add(isAheadBy);
    return clockTime.minute == 0 ? timeWords.hour(clockTime.hour) : timeWords.time(clockTime);
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: _hoursWidth,
    child: Stack(
      clipBehavior: Clip.none,
      children: [
        for (var hour = 1; hour < Duration.hoursPerDay; hour++)
          Positioned(
            top: hour * hourHeight - 8,
            left: 0,
            right: 8,
            child: Text(
              _labelOf(hour),
              textAlign: TextAlign.right,
              textScaler: TextScaler.noScaling,
              style: TextStyle(fontSize: 11, color: context.palette.soft),
            ),
          ),
      ],
    ),
  );
}

/// One day's hours, with its events and the line that shows the time.
class _DayColumn extends StatelessWidget {
  const _DayColumn({
    required this.day,
    required this.placedEntries,
    required this.clockNow,
    required this.dimsPastEvents,
    required this.timeWords,
    required this.onOpen,
    required this.onCreate,
    required this.createsOnTap,
    required this.drags,
    required this.dragged,
  });

  final DateTime day;
  final List<PlacedEntry> placedEntries;
  final DateTime clockNow;
  final bool dimsPastEvents;
  final TimeWords timeWords;
  final OpenEntry onOpen;
  final CreateAt onCreate;
  final bool createsOnTap;
  final DragCallbacks drags;

  /// The event that is dragged. It is paler here, where it still is.
  final CalendarEntry? dragged;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.card,
        border: Border(left: BorderSide(color: palette.edge)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) => Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: DragArea(
                onStart: (_, onScreen, {required byFinger}) {
                  drags.onStart(null, DragPart.end, day, onScreen, byFinger: byFinger);
                },
                onMove: drags.onMove,
                onDrop: drags.onDrop,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  onTapUp: (details) {
                    drags.onLetGo();
                    if (createsOnTap) _createAt(context, details.localPosition);
                  },
                ),
              ),
            ),
            for (var hour = 1; hour <= Duration.hoursPerDay; hour++)
              Positioned(
                top: hour * hourHeight - 1,
                left: 0,
                right: 0,
                child: IgnorePointer(child: Container(height: 1, color: palette.hourLine)),
              ),
            for (final placed in placedEntries) _buildEntry(placed, constraints.maxWidth),
            if (day == dayOf(clockNow)) _buildNowLine(palette.ink),
          ],
        ),
      ),
    );
  }

  /// Creates an event at the half hour that was pressed.
  void _createAt(BuildContext context, Offset position) {
    final box = context.findRenderObject()! as RenderBox;
    final column = box.localToGlobal(Offset.zero) & box.size;
    final minutes = position.dy / hourHeight * Duration.minutesPerHour;
    final startMinutes = minutes ~/ newEventStepMinutes * newEventStepMinutes;
    final top = column.top + startMinutes / Duration.minutesPerHour * hourHeight;
    final place = Rect.fromLTWH(column.left, top, column.width, hourHeight);
    onCreate(day.add(Duration(minutes: startMinutes)), place, allDay: false);
  }

  Widget _buildEntry(PlacedEntry placed, double columnWidth) {
    // Free space on the right, to tap or click for a new event.
    final laneWidth = (columnWidth - 9) / placed.laneCount;
    final top = heightOf(placed.start) + 1;
    final height = heightOf(placed.end) - 2 - top;
    final hasEdges = placed.entry.canChange && height >= _lowestWithEdges;
    // An event over midnight has one edge on each day.
    final hasTopEdge = hasEdges && placed.entry.startsOn(day);
    final hasBottomEdge = hasEdges && !placed.entry.end.isAfter(addDays(day, 1));
    return Positioned(
      // A drag goes on when an event above this one comes or goes.
      key: ValueKey((placed.entry.instance.eventId, placed.entry.start)),
      left: 3 + placed.lane * laneWidth,
      width: laneWidth - (placed.lane < placed.laneCount - 1 ? 2 : 0),
      top: top,
      height: height,
      child: DragArea(
        onStart: (inBlock, onScreen, {required byFinger}) {
          if (!placed.entry.canMove) return;
          var part = DragPart.whole;
          // A finger is too wide for the edges. It gets handles instead.
          if (!byFinger && hasTopEdge && inBlock.dy < _edgeHeight) part = DragPart.start;
          if (!byFinger && hasBottomEdge && inBlock.dy > height - _edgeHeight) part = DragPart.end;
          drags.onStart(placed.entry, part, day, onScreen, byFinger: byFinger);
        },
        onMove: drags.onMove,
        onDrop: drags.onDrop,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Opacity(
              opacity: _isDragged(placed.entry) ? 0.4 : 1,
              child: _GridBlock(
                entry: placed.entry,
                isDimmed: dimsPastEvents && !placed.entry.end.isAfter(clockNow),
                timeWords: timeWords,
                onOpen: onOpen,
              ),
            ),
            if (hasTopEdge) const Align(alignment: Alignment.topCenter, child: _EdgeCursor()),
            if (hasBottomEdge) const Align(alignment: Alignment.bottomCenter, child: _EdgeCursor()),
          ],
        ),
      ),
    );
  }

  bool _isDragged(CalendarEntry entry) {
    final dragged = this.dragged;
    if (dragged == null) return false;
    return entry.instance.eventId == dragged.instance.eventId && entry.start == dragged.start;
  }

  Widget _buildNowLine(Color colour) => Positioned(
    top: heightOf(clockNow.difference(day)) - 5,
    left: -5,
    right: 0,
    height: 10,
    child: IgnorePointer(
      child: Row(
        children: [
          Container(
            width: 10,
            decoration: BoxDecoration(color: colour, shape: BoxShape.circle),
          ),
          Expanded(child: Container(height: 2, color: colour)),
        ],
      ),
    ),
  );
}

/// Shows on an edge that a mouse can change the length there.
class _EdgeCursor extends StatelessWidget {
  const _EdgeCursor();

  @override
  Widget build(BuildContext context) => const MouseRegion(
    cursor: SystemMouseCursors.resizeUpDown,
    opaque: false,
    hitTestBehavior: HitTestBehavior.translucent,
    child: SizedBox(height: _edgeHeight, width: double.infinity),
  );
}

/// An event between the hours: its title, and when there is room its time.
class _GridBlock extends StatelessWidget {
  const _GridBlock({
    required this.entry,
    required this.isDimmed,
    required this.timeWords,
    required this.onOpen,
  });

  final CalendarEntry entry;
  final bool isDimmed;
  final TimeWords timeWords;
  final OpenEntry onOpen;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final isLow = constraints.maxHeight < 30;
      return EventBlock(
        entry: entry,
        timeWords: timeWords,
        onOpen: onOpen,
        isDimmed: isDimmed,
        padding: EdgeInsets.symmetric(horizontal: 8, vertical: isLow ? 1 : 4),
        // Cuts off what does not fit, instead of failing on large text.
        child: SingleChildScrollView(
          physics: const NeverScrollableScrollPhysics(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                entry.title,
                maxLines: constraints.maxHeight > 80 ? 3 : 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13, height: 17 / 13, fontWeight: FontWeight.w700),
              ),
              Text(
                _timeAndPlace(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, height: 15 / 11),
              ),
            ],
          ),
        ),
      );
    },
  );

  /// The start and the place, or the whole time when there is no place.
  String _timeAndPlace() {
    final start = timeWords.time(entry.start);
    if (entry.instance.location.isNotEmpty) return '$start, ${entry.instance.location}';
    final isShort = entry.end.difference(entry.start) < const Duration(hours: 1);
    return isShort ? start : timeWords.range(entry.start, entry.end);
  }
}
