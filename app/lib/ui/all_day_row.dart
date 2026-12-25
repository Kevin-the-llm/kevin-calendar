// The row above the hours, for events of a whole day or longer.
import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import 'dates.dart';
import 'day_drag.dart';
import 'empty_place.dart';
import 'entry_layout.dart';
import 'event_block.dart';
import 'look.dart';
import 'time_drag.dart';

const _barHeight = 24.0;
const _barGap = 3.0;

/// More rows of all-day events than this scroll.
const _mostBarRows = 4;

/// Whole days and longer, over the hours.
class AllDayRow extends StatelessWidget {
  const AllDayRow({
    super.key,
    required this.days,
    required this.hoursWidth,
    required this.bars,
    required this.timeWords,
    required this.onOpen,
    required this.onCreate,
    required this.onMove,
    required this.createsOnTap,
  });

  final List<DateTime> days;
  final double hoursWidth;
  final List<PlacedBar> bars;
  final TimeWords timeWords;
  final OpenEntry onOpen;
  final CreateAt onCreate;
  final MoveEntry onMove;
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
      height: _rowsHeight(shownRowCount),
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
              child: SizedBox(height: _rowsHeight(rowCount) - 1, child: _buildBars()),
            ),
          Positioned.fill(
            child: DropDays(days: days, onMove: onMove),
          ),
        ],
      ),
    );
  }

  /// With 5 above the first row and 6 under the last, and the line.
  double _rowsHeight(int rowCount) => rowCount * (_barHeight + _barGap) - _barGap + 12;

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
              child: DayDraggable(
                entry: bar.entry,
                days: days.sublist(bar.firstColumn, bar.columnAfter),
                child: BarBlock(entry: bar.entry, timeWords: timeWords, onOpen: onOpen),
              ),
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
