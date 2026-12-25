import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import '../data/days.dart';
import 'dates.dart';
import 'look.dart';
import 'mini_month.dart';

const _narrowestMonth = 230.0;
const _mostColumns = 4;
const _gap = 24.0;

/// Twelve small months. Days with events have a dot.
class YearGrid extends StatelessWidget {
  const YearGrid({
    super.key,
    required this.data,
    required this.year,
    required this.onDay,
    required this.onMonth,
  });

  final CalendarData data;
  final int year;
  final ValueChanged<DateTime> onDay;

  /// Called with the first day of the month whose name was tapped.
  final ValueChanged<DateTime> onMonth;

  /// Every day of the year that something happens on.
  Set<DateTime> _findBusyDays() {
    final firstDay = DateTime.utc(year), dayAfter = DateTime.utc(year + 1);
    final busyDays = <DateTime>{};
    for (final entry in data.entriesBetween(firstDay, dayAfter)) {
      var day = dayOf(entry.start);
      busyDays.add(day);
      day = addDays(day, 1);
      while (day.isBefore(dayAfter) && entry.isOn(day)) {
        busyDays.add(day);
        day = addDays(day, 1);
      }
    }
    return busyDays;
  }

  @override
  Widget build(BuildContext context) {
    final busyDays = _findBusyDays();
    return ColoredBox(
      color: context.palette.card,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final roomForMonths = constraints.maxWidth - _gap;
          final columns = (roomForMonths ~/ (_narrowestMonth + _gap)).clamp(1, _mostColumns);
          final monthWidth = roomForMonths / columns - _gap;
          return SingleChildScrollView(
            padding: const EdgeInsets.all(_gap),
            child: Wrap(
              spacing: _gap,
              runSpacing: _gap,
              children: [
                for (var month = 1; month <= DateTime.monthsPerYear; month++)
                  SizedBox(
                    width: monthWidth.floorToDouble(),
                    child: _buildMonth(DateTime.utc(year, month), busyDays),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildMonth(DateTime month, Set<DateTime> busyDays) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      TextButton(
        onPressed: () => onMonth(month),
        child: Text(
          monthName(month),
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
        ),
      ),
      MonthNumbers(
        month: month,
        today: data.today,
        busyDays: busyDays,
        weekStart: data.settings.weekStart,
        rowHeight: 30,
        showsOtherMonths: false,
        onDay: onDay,
      ),
    ],
  );
}
