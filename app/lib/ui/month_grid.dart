// The month view, and the custom view of two weeks or more: a row for each
// week, with the events under each day's number.
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import '../data/days.dart';
import '../data/models.dart';
import 'dates.dart';
import 'day_drag.dart';
import 'empty_place.dart';
import 'entry_layout.dart';
import 'event_block.dart';
import 'event_colours.dart';
import 'look.dart';
import 'time_drag.dart';

/// The number of a day, with the space above it.
const _numberHeight = 34.0;
const _entryHeight = 22.0;
const _entryGap = 3.0;
const _weekNumberWidth = 32.0;

/// Below this width a day has room for a title only.
const _narrowDay = 90.0;

/// Called with a day whose events don't all fit, and where it is on screen.
typedef ShowDay = void Function(DateTime day, Rect place);

class MonthGrid extends StatefulWidget {
  const MonthGrid({
    super.key,
    required this.data,
    required this.days,
    required this.month,
    required this.onOpen,
    required this.onCreate,
    required this.onMove,
    required this.createsOnTap,
    required this.onDay,
    required this.onMore,
    required this.onStep,
  });

  final CalendarData data;

  /// Whole weeks, or their working days.
  final List<DateTime> days;

  /// The days outside this month are paler. Null makes them all the same.
  final DateTime? month;
  final OpenEntry onOpen;
  final CreateAt onCreate;
  final MoveEntry onMove;
  final bool createsOnTap;

  /// Called with the day whose number was tapped.
  final ValueChanged<DateTime> onDay;
  final ShowDay onMore;

  /// Called with 1 or -1 when the person scrolls to another month.
  final ValueChanged<int> onStep;

  @override
  State<MonthGrid> createState() => _MonthGridState();
}

class _MonthGridState extends State<MonthGrid> {
  /// One turn of a wheel sends many events. Only the first of them counts.
  static const _timeBetweenSteps = Duration(milliseconds: 350);
  final _sinceLastScroll = Stopwatch();

  void _onScroll(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || event.scrollDelta.dy == 0) return;
    final isSameTurn = _sinceLastScroll.isRunning && _sinceLastScroll.elapsed < _timeBetweenSteps;
    _sinceLastScroll
      ..reset()
      ..start();
    if (!isSameTurn) widget.onStep(event.scrollDelta.dy > 0 ? 1 : -1);
  }

  @override
  Widget build(BuildContext context) {
    final settings = widget.data.settings;
    final daysPerRow = settings.showWeekends ? DateTime.daysPerWeek : DateTime.friday;
    final weeks = <List<DateTime>>[];
    for (var firstIndex = 0; firstIndex < widget.days.length; firstIndex += daysPerRow) {
      weeks.add(widget.days.sublist(firstIndex, firstIndex + daysPerRow));
    }
    return Listener(
      onPointerSignal: _onScroll,
      child: Column(
        children: [
          _WeekdayHeads(days: weeks.first, showsWeekNumbers: settings.showWeekNumbers),
          for (final week in weeks)
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (settings.showWeekNumbers) _WeekNumber(firstDay: week.first),
                  Expanded(child: _buildWeek(week, settings)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildWeek(List<DateTime> week, Settings settings) => _WeekRow(
    days: week,
    firstShownDay: widget.days.first,
    bars: placeInWeek(week, widget.data.entriesBetween(week.first, addDays(week.last, 1))),
    today: widget.data.today,
    clockNow: widget.data.clockNow,
    dimsPastEvents: settings.dimPastEvents,
    timeWords: TimeWords.of(settings.timeFormat),
    grid: widget,
  );
}

class _WeekdayHeads extends StatelessWidget {
  const _WeekdayHeads({required this.days, required this.showsWeekNumbers});

  final List<DateTime> days;
  final bool showsWeekNumbers;

  @override
  Widget build(BuildContext context) => Container(
    height: 36,
    padding: EdgeInsets.only(left: showsWeekNumbers ? _weekNumberWidth : 0),
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: context.palette.edge)),
    ),
    child: Row(
      children: [
        for (final day in days)
          Expanded(
            child: Text(
              shortWeekdayName(day),
              textAlign: TextAlign.center,
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: context.palette.soft,
              ),
            ),
          ),
      ],
    ),
  );
}

class _WeekNumber extends StatelessWidget {
  const _WeekNumber({required this.firstDay});

  final DateTime firstDay;

  @override
  Widget build(BuildContext context) => Container(
    width: _weekNumberWidth,
    padding: const EdgeInsets.only(top: 13),
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: context.palette.edge)),
    ),
    child: Text(
      '${weekNumber(firstDay)}',
      semanticsLabel: 'Week ${weekNumber(firstDay)}',
      textAlign: TextAlign.center,
      textScaler: TextScaler.noScaling,
      style: TextStyle(fontSize: 11, color: context.palette.soft),
    ),
  );
}

/// One week: its days side by side, and its events over them.
class _WeekRow extends StatelessWidget {
  const _WeekRow({
    required this.days,
    required this.firstShownDay,
    required this.bars,
    required this.today,
    required this.clockNow,
    required this.dimsPastEvents,
    required this.timeWords,
    required this.grid,
  });

  final List<DateTime> days;
  final DateTime firstShownDay;
  final List<PlacedBar> bars;
  final DateTime today;
  final DateTime clockNow;
  final bool dimsPastEvents;
  final TimeWords timeWords;
  final MonthGrid grid;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final dayWidth = constraints.maxWidth / days.length;
      final roomForEntries = constraints.maxHeight - _numberHeight - _entryGap;
      final rowsThatFit = (roomForEntries / (_entryHeight + _entryGap)).floor();
      // The last row is for "2 more".
      final shownRows = rowsThatFit < 1 ? 0 : rowsThatFit - 1;
      return Stack(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [for (final day in days) Expanded(child: _buildDay(context, day))],
          ),
          for (final bar in bars)
            if (bar.row < shownRows)
              Positioned(
                left: bar.firstColumn * dayWidth + _sideSpace(dayWidth),
                width:
                    (bar.columnAfter - bar.firstColumn) * dayWidth - 2 * _sideSpace(dayWidth) - 1,
                top: _topOfRow(bar.row),
                height: _entryHeight,
                child: DayDraggable(
                  entry: bar.entry,
                  days: days.sublist(bar.firstColumn, bar.columnAfter),
                  child: _MonthEntry(
                    entry: bar.entry,
                    isNarrow: dayWidth < _narrowDay,
                    isDimmed: dimsPastEvents && !bar.entry.end.isAfter(clockNow),
                    timeWords: timeWords,
                    onOpen: grid.onOpen,
                  ),
                ),
              ),
          for (final (column, day) in days.indexed)
            if (_countHidden(column, shownRows) > 0 && rowsThatFit > 0)
              Positioned(
                left: column * dayWidth,
                width: dayWidth,
                top: _topOfRow(shownRows),
                height: _entryHeight,
                child: _MoreButton(
                  day: day,
                  count: _countHidden(column, shownRows),
                  isNarrow: dayWidth < _narrowDay,
                  onMore: grid.onMore,
                ),
              ),
          Positioned.fill(
            child: DropDays(days: days, onMove: grid.onMove),
          ),
        ],
      );
    },
  );

  double _sideSpace(double dayWidth) => dayWidth < _narrowDay ? 1 : 6;

  double _topOfRow(int row) => _numberHeight + _entryGap + row * (_entryHeight + _entryGap);

  /// How many events of a day have no row.
  int _countHidden(int column, int shownRows) {
    var count = 0;
    for (final bar in bars) {
      final isOnDay = bar.firstColumn <= column && column < bar.columnAfter;
      if (isOnDay && bar.row >= shownRows) count++;
    }
    return count;
  }

  Widget _buildDay(BuildContext context, DateTime day) {
    final palette = context.palette;
    final month = grid.month;
    final isPale = month != null && monthOf(day) != monthOf(month);
    final edge = BorderSide(color: palette.edge);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: isPale ? palette.otherMonth : palette.card,
        border: Border(right: edge, bottom: edge),
      ),
      child: Stack(
        alignment: Alignment.topCenter,
        children: [
          Positioned.fill(
            child: EmptyPlace(
              createsOnTap: grid.createsOnTap,
              onPressed: (_, place) => grid.onCreate(day, place, allDay: true),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: _DayNumber(
              day: day,
              showsMonth: day.day == 1 || day == firstShownDay,
              isToday: day == today,
              isPale: isPale,
              onTap: () => grid.onDay(day),
            ),
          ),
        ],
      ),
    );
  }
}

class _DayNumber extends StatelessWidget {
  const _DayNumber({
    required this.day,
    required this.showsMonth,
    required this.isToday,
    required this.isPale,
    required this.onTap,
  });

  final DateTime day;

  /// Writes "1 Dec" instead of "1".
  final bool showsMonth;
  final bool isToday;
  final bool isPale;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    var colour = isPale ? palette.soft : palette.ink;
    if (isToday) colour = palette.onAccent;
    return Semantics(
      button: true,
      label: isToday ? 'Today, ${fullDay(day)}' : fullDay(day),
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          height: 28,
          constraints: const BoxConstraints(minWidth: 28),
          padding: EdgeInsets.symmetric(horizontal: showsMonth ? 6 : 0),
          decoration: BoxDecoration(
            color: isToday ? palette.accent : null,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Center(
            widthFactor: 1,
            // "30 Nov" is wider than a day on a small phone.
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                showsMonth ? '${day.day} ${shortMonthName(day)}' : '${day.day}',
                textScaler: TextScaler.noScaling,
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: colour),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// An event under a day: filled when it is long, else a dot with the time.
class _MonthEntry extends StatelessWidget {
  const _MonthEntry({
    required this.entry,
    required this.isNarrow,
    required this.isDimmed,
    required this.timeWords,
    required this.onOpen,
  });

  final CalendarEntry entry;

  /// Leaves the dot and the time out, and fills the block instead.
  final bool isNarrow;
  final bool isDimmed;
  final TimeWords timeWords;
  final OpenEntry onOpen;

  @override
  Widget build(BuildContext context) {
    final isFilled = entry.isLong || isNarrow;
    return EventBlock(
      entry: entry,
      timeWords: timeWords,
      onOpen: onOpen,
      isDimmed: isDimmed && isFilled,
      isFilled: isFilled,
      radius: isNarrow ? 4 : 6,
      padding: EdgeInsets.symmetric(horizontal: isNarrow ? 3 : 6),
      child: Row(
        children: [
          // A task brings its own round mark.
          if (!isFilled && !entry.isTask) ...[
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: eventColours(context, entry.colour).fill,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
          ],
          Expanded(
            child: Text(
              isFilled ? entry.title : '${timeWords.shortTime(entry.start)} ${entry.title}',
              maxLines: 1,
              softWrap: false,
              // Three dots would take half of a narrow day.
              overflow: isNarrow ? TextOverflow.clip : TextOverflow.ellipsis,
              textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
              style: TextStyle(
                fontSize: isNarrow ? 10.5 : 12,
                fontWeight: isFilled ? FontWeight.w700 : FontWeight.w400,
                color: isDimmed && !isFilled ? context.palette.soft : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Opens the list of a day whose events don't all fit.
class _MoreButton extends StatelessWidget {
  const _MoreButton({
    required this.day,
    required this.count,
    required this.isNarrow,
    required this.onMore,
  });

  final DateTime day;
  final int count;
  final bool isNarrow;
  final ShowDay onMore;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: '$count more on ${fullDay(day)}',
    excludeSemantics: true,
    onTap: () => _press(context),
    child: InkWell(
      onTap: () => _press(context),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: isNarrow ? 4 : 12),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(
            isNarrow ? '+$count' : '$count more',
            maxLines: 1,
            textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
            style: TextStyle(
              fontSize: isNarrow ? 10.5 : 12,
              fontWeight: FontWeight.w700,
              color: context.palette.soft,
            ),
          ),
        ),
      ),
    ),
  );

  void _press(BuildContext context) {
    final box = context.findRenderObject()! as RenderBox;
    onMore(day, box.localToGlobal(Offset.zero) & box.size);
  }
}
