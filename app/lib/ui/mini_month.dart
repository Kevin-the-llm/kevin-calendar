// The small month: in the side panel, in the pull-down of a phone, and twelve
// times in the year view.
import 'package:material_ui/material_ui.dart';

import '../data/days.dart';
import 'calendar_view.dart';
import 'dates.dart';
import 'look.dart';

/// The days of one month as numbers to tap.
class MonthNumbers extends StatelessWidget {
  const MonthNumbers({
    super.key,
    required this.month,
    required this.today,
    required this.weekStart,
    required this.onDay,
    this.pickedDay,
    this.busyDays = const {},
    this.rowHeight = 26,
    this.showsOtherMonths = true,
  });

  /// Any day of the month.
  final DateTime month;
  final DateTime today;

  /// The day that the calendar is on.
  final DateTime? pickedDay;

  /// These get a dot.
  final Set<DateTime> busyDays;
  final String weekStart;
  final double rowHeight;

  /// False leaves the days of the months around this one empty.
  final bool showsOtherMonths;
  final ValueChanged<DateTime> onDay;

  @override
  Widget build(BuildContext context) {
    final days = daysOfMonthRows(month, weekStart);
    const daysPerWeek = DateTime.daysPerWeek;
    return Column(
      spacing: 2,
      children: [
        Row(
          children: [
            for (final day in days.take(daysPerWeek)) Expanded(child: _buildLetter(context, day)),
          ],
        ),
        for (var firstIndex = 0; firstIndex < days.length; firstIndex += daysPerWeek)
          Row(
            children: [
              for (final day in days.skip(firstIndex).take(daysPerWeek))
                Expanded(child: _buildDay(context, day)),
            ],
          ),
      ],
    );
  }

  Widget _buildLetter(BuildContext context, DateTime day) => ExcludeSemantics(
    child: Container(
      height: rowHeight,
      alignment: Alignment.center,
      child: Text(
        weekdayName(day)[0],
        textScaler: TextScaler.noScaling,
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: context.palette.soft),
      ),
    ),
  );

  Widget _buildDay(BuildContext context, DateTime day) {
    final isInMonth = monthOf(day) == monthOf(month);
    if (!isInMonth && !showsOtherMonths) return SizedBox(height: rowHeight);
    final palette = context.palette;
    final isToday = day == today;
    final isPicked = day == pickedDay;
    var inkColour = isInMonth ? palette.ink : palette.soft;
    if (isPicked) inkColour = palette.tintInk;
    if (isToday) inkColour = palette.onAccent;
    Color? fill;
    if (isPicked) fill = palette.tint;
    if (isToday) fill = palette.accent;
    return Semantics(
      button: true,
      selected: isPicked,
      label: isToday ? 'Today, ${fullDay(day)}' : fullDay(day),
      excludeSemantics: true,
      onTap: () => onDay(day),
      child: InkWell(
        onTap: () => onDay(day),
        borderRadius: BorderRadius.circular(rowHeight / 2),
        child: Container(
          height: rowHeight,
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(rowHeight / 2),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Center(
                child: Text(
                  '${day.day}',
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                    fontSize: rowHeight > 30 ? 14 : 12,
                    fontWeight: isToday || isPicked ? FontWeight.w800 : FontWeight.w400,
                    color: inkColour,
                  ),
                ),
              ),
              if (isInMonth && busyDays.contains(day))
                Align(
                  alignment: const Alignment(0, 0.85),
                  child: Container(
                    width: 4,
                    height: 4,
                    decoration: BoxDecoration(
                      color: isToday ? palette.onAccent : palette.accent,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A small month with arrows, to jump to a day.
class MiniMonth extends StatefulWidget {
  const MiniMonth({
    super.key,
    required this.day,
    required this.today,
    required this.weekStart,
    required this.onDay,
    this.rowHeight = 26,
  });

  /// The day that the calendar is on. Its month is shown at first.
  final DateTime day;
  final DateTime today;
  final String weekStart;
  final double rowHeight;
  final ValueChanged<DateTime> onDay;

  @override
  State<MiniMonth> createState() => _MiniMonthState();
}

class _MiniMonthState extends State<MiniMonth> {
  late DateTime _month = monthOf(widget.day);

  @override
  void didUpdateWidget(MiniMonth oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.day != widget.day) _month = monthOf(widget.day);
  }

  void _step(int months) => setState(() => _month = addMonths(_month, months));

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Row(
        children: [
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              monthAndYear(_month),
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          _buildArrow(Icons.chevron_left, 'Earlier month', -1),
          _buildArrow(Icons.chevron_right, 'Later month', 1),
        ],
      ),
      const SizedBox(height: 4),
      MonthNumbers(
        month: _month,
        today: widget.today,
        pickedDay: widget.day,
        weekStart: widget.weekStart,
        rowHeight: widget.rowHeight,
        onDay: widget.onDay,
      ),
    ],
  );

  Widget _buildArrow(IconData icon, String tooltip, int months) => IconButton(
    tooltip: tooltip,
    icon: Icon(icon, size: 18),
    visualDensity: VisualDensity.compact,
    onPressed: () => _step(months),
  );
}
