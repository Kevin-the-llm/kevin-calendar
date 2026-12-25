// The days along the top of the day and week views.
import 'package:material_ui/material_ui.dart';

import 'dates.dart';
import 'look.dart';

/// The names and numbers of the days along the top.
class DayHeads extends StatelessWidget {
  const DayHeads({
    super.key,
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
