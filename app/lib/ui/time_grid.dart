// The day and week views, and the custom view of up to seven days: a column of
// hours for each day.
import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import '../data/days.dart';
import '../data/models.dart';
import 'dates.dart';
import 'entry_layout.dart';
import 'event_block.dart';
import 'look.dart';

const _hourHeight = 56.0;
const _hoursWidth = 56.0;
const _barHeight = 24.0;
const _barGap = 3.0;

/// A tap on the grid means the half hour that it is in.
const _tapStepMinutes = 30;

/// Where the grid is scrolled to at first.
const _firstHourShown = 7;

/// More rows of all-day events than this scroll.
const _mostBarRows = 4;

/// Called with the start of a new event, and where it goes on the screen.
typedef CreateAt = void Function(DateTime start, Rect place, {required bool allDay});

class TimeGrid extends StatefulWidget {
  const TimeGrid({
    super.key,
    required this.data,
    required this.settings,
    required this.days,
    required this.onOpen,
    required this.onCreate,
    required this.createsOnTap,
  });

  final CalendarData data;
  final Settings settings;
  final List<DateTime> days;
  final OpenEntry onOpen;
  final CreateAt onCreate;

  /// True makes a tap on an empty place create an event. False waits for a long
  /// press, because on a phone a tap is easily an accident.
  final bool createsOnTap;

  @override
  State<TimeGrid> createState() => _TimeGridState();
}

class _TimeGridState extends State<TimeGrid> {
  // A little further, so half a label is never cut off at the top.
  final _scroll = ScrollController(initialScrollOffset: _firstHourShown * _hourHeight + 8);

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final days = widget.days;
    final entries = widget.data.entriesBetween(days.first, addDays(days.last, 1));
    final timeWords = TimeWords.of(widget.settings.timeFormat);
    final secondaryZoneIsAheadBy = widget.data.secondaryZoneIsAheadBy(days.first);
    final hoursWidth = secondaryZoneIsAheadBy == null ? _hoursWidth : 2 * _hoursWidth;
    final longEntries = entries.where((entry) => entry.isLong).toList();
    return Column(
      children: [
        _DayHeads(
          days: days,
          today: widget.data.today,
          hoursWidth: hoursWidth,
          // A day view can start in the middle of a week.
          weekNumber: widget.settings.showWeekNumbers
              ? weekNumber(weekOf(days.first, widget.settings.weekStart))
              : null,
        ),
        _AllDayRow(
          days: days,
          hoursWidth: hoursWidth,
          bars: placeBars(days, longEntries),
          timeWords: timeWords,
          onOpen: widget.onOpen,
          onCreate: widget.onCreate,
          createsOnTap: widget.createsOnTap,
        ),
        Expanded(
          child: SingleChildScrollView(
            controller: _scroll,
            child: SizedBox(
              height: Duration.hoursPerDay * _hourHeight,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (secondaryZoneIsAheadBy != null)
                    _HourLabels(timeWords: timeWords, isAheadBy: secondaryZoneIsAheadBy),
                  _HourLabels(timeWords: timeWords),
                  for (final day in days)
                    Expanded(
                      child: _DayColumn(
                        day: day,
                        placedEntries: placeInDay(day, entries),
                        clockNow: widget.data.clockNow,
                        dimsPastEvents: widget.settings.dimPastEvents,
                        timeWords: timeWords,
                        onOpen: widget.onOpen,
                        onCreate: widget.onCreate,
                        createsOnTap: widget.createsOnTap,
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
}

/// The names and numbers of the days along the top.
class _DayHeads extends StatelessWidget {
  const _DayHeads({
    required this.days,
    required this.today,
    required this.hoursWidth,
    required this.weekNumber,
  });

  final List<DateTime> days;
  final DateTime today;
  final double hoursWidth;

  /// Null leaves it out.
  final int? weekNumber;

  @override
  Widget build(BuildContext context) => Container(
    height: 72,
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: context.palette.edge)),
    ),
    child: Row(
      children: [
        SizedBox(
          width: hoursWidth,
          child: weekNumber == null
              ? null
              : Text(
                  'W$weekNumber',
                  semanticsLabel: 'Week $weekNumber',
                  textAlign: TextAlign.center,
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(fontSize: 11, color: context.palette.soft),
                ),
        ),
        for (final day in days)
          Expanded(
            child: DayHead(day: day, isToday: day == today),
          ),
      ],
    ),
  );
}

/// A weekday over a number, which stands on a filled circle today.
class DayHead extends StatelessWidget {
  const DayHead({super.key, required this.day, required this.isToday, this.numberSize = 20});

  final DateTime day;
  final bool isToday;
  final double numberSize;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      label: isToday ? 'Today, ${fullDay(day)}' : fullDay(day),
      excludeSemantics: true,
      // Large text shrinks here, because the columns stay narrow.
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              shortWeekdayName(day),
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: palette.soft),
            ),
            const SizedBox(height: 2),
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: isToday
                  ? BoxDecoration(color: palette.accent, shape: BoxShape.circle)
                  : null,
              child: Text(
                '${day.day}',
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  fontSize: numberSize,
                  fontWeight: FontWeight.w700,
                  color: isToday ? palette.onAccent : palette.ink,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Whole days and longer, over the hours.
class _AllDayRow extends StatelessWidget {
  const _AllDayRow({
    required this.days,
    required this.hoursWidth,
    required this.bars,
    required this.timeWords,
    required this.onOpen,
    required this.onCreate,
    required this.createsOnTap,
  });

  final List<DateTime> days;
  final double hoursWidth;
  final List<PlacedBar> bars;
  final TimeWords timeWords;
  final OpenEntry onOpen;
  final CreateAt onCreate;
  final bool createsOnTap;

  @override
  Widget build(BuildContext context) {
    final edge = BorderSide(color: context.palette.edge);
    var rowCount = 1;
    for (final bar in bars) {
      if (bar.row >= rowCount) rowCount = bar.row + 1;
    }
    final shownRowCount = rowCount > _mostBarRows ? _mostBarRows : rowCount;
    return Container(
      height: _heightOf(shownRowCount),
      padding: EdgeInsets.only(left: hoursWidth),
      decoration: BoxDecoration(border: Border(bottom: edge)),
      child: Stack(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final day in days)
                Expanded(
                  child: DecoratedBox(
                    decoration: BoxDecoration(border: Border(left: edge)),
                    child: EmptyPlace(
                      createsOnTap: createsOnTap,
                      onPressed: (_, place) => onCreate(day, place, allDay: true),
                    ),
                  ),
                ),
            ],
          ),
          // Without a scroll view, taps beside the bars reach the days.
          if (rowCount <= _mostBarRows)
            _buildBars()
          else
            SingleChildScrollView(
              child: SizedBox(height: _heightOf(rowCount) - 1, child: _buildBars()),
            ),
        ],
      ),
    );
  }

  /// With 5 above the first row and 6 under the last, and the line.
  double _heightOf(int rowCount) => rowCount * (_barHeight + _barGap) - _barGap + 12;

  Widget _buildBars() => LayoutBuilder(
    builder: (context, constraints) {
      final columnWidth = constraints.maxWidth / days.length;
      return Stack(
        children: [
          for (final bar in bars)
            Positioned(
              left: bar.firstColumn * columnWidth + 4,
              width: (bar.columnAfter - bar.firstColumn) * columnWidth - 7,
              top: 5 + bar.row * (_barHeight + _barGap),
              height: _barHeight,
              child: BarBlock(entry: bar.entry, timeWords: timeWords, onOpen: onOpen),
            ),
        ],
      );
    },
  );
}

/// A one-line block for an all-day event.
class BarBlock extends StatelessWidget {
  const BarBlock({super.key, required this.entry, required this.timeWords, required this.onOpen});

  final CalendarEntry entry;
  final TimeWords timeWords;
  final OpenEntry onOpen;

  @override
  Widget build(BuildContext context) => EventBlock(
    entry: entry,
    timeWords: timeWords,
    onOpen: onOpen,
    radius: 6,
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: Align(
      alignment: Alignment.centerLeft,
      child: Text(
        entry.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
      ),
    ),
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
            top: hour * _hourHeight - 8,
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
  });

  final DateTime day;
  final List<PlacedEntry> placedEntries;
  final DateTime clockNow;
  final bool dimsPastEvents;
  final TimeWords timeWords;
  final OpenEntry onOpen;
  final CreateAt onCreate;
  final bool createsOnTap;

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
              child: EmptyPlace(createsOnTap: createsOnTap, onPressed: _createAt),
            ),
            for (var hour = 1; hour <= Duration.hoursPerDay; hour++)
              Positioned(
                top: hour * _hourHeight - 1,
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
  void _createAt(Offset position, Rect column) {
    final minutes = position.dy / _hourHeight * Duration.minutesPerHour;
    final startMinutes = minutes ~/ _tapStepMinutes * _tapStepMinutes;
    final top = column.top + startMinutes / Duration.minutesPerHour * _hourHeight;
    final place = Rect.fromLTWH(column.left, top, column.width, _hourHeight);
    onCreate(day.add(Duration(minutes: startMinutes)), place, allDay: false);
  }

  Widget _buildEntry(PlacedEntry placed, double columnWidth) {
    // Free space on the right, to tap or click for a new event.
    final laneWidth = (columnWidth - 9) / placed.laneCount;
    final top = _heightOf(placed.start) + 1;
    return Positioned(
      left: 3 + placed.lane * laneWidth,
      width: laneWidth - (placed.lane < placed.laneCount - 1 ? 2 : 0),
      top: top,
      height: _heightOf(placed.end) - 2 - top,
      child: _GridBlock(
        entry: placed.entry,
        isDimmed: dimsPastEvents && !placed.entry.end.isAfter(clockNow),
        timeWords: timeWords,
        onOpen: onOpen,
      ),
    );
  }

  Widget _buildNowLine(Color colour) => Positioned(
    top: _heightOf(clockNow.difference(day)) - 5,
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

  double _heightOf(Duration time) => time.inMinutes / Duration.minutesPerHour * _hourHeight;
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

/// An empty part of a view. A tap or a long press there creates an event. It is
/// hidden from screen readers, which have the create button.
class EmptyPlace extends StatelessWidget {
  const EmptyPlace({super.key, required this.createsOnTap, required this.onPressed});

  final bool createsOnTap;

  /// Called with the position inside, and where this is on the screen.
  final void Function(Offset position, Rect place) onPressed;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    excludeFromSemantics: true,
    onTapUp: createsOnTap ? (details) => _press(context, details.localPosition) : null,
    onLongPressStart: createsOnTap ? null : (details) => _press(context, details.localPosition),
  );

  void _press(BuildContext context, Offset position) {
    final box = context.findRenderObject()! as RenderBox;
    onPressed(position, box.localToGlobal(Offset.zero) & box.size);
  }
}
