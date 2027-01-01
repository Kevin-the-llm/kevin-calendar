// The time in other cities, under the calendars.
import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import '../data/days.dart';
import 'dates.dart';
import 'look.dart';
import 'side_panel.dart';

/// The cities that the person picked in the settings. The calendar screen draws
/// it again every minute.
class WorldClock extends StatelessWidget {
  const WorldClock({super.key, required this.data});

  final CalendarData data;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const PanelHeading('World clock'),
      for (final zone in data.settings.worldClock) _buildCity(context, zone),
    ],
  );

  Widget _buildCity(BuildContext context, String zone) {
    final clockTime = data.clockNowIn(zone);
    if (clockTime == null) return const SizedBox.shrink();
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Row(
          spacing: 10,
          children: [
            Expanded(child: Text(zoneWords(zone), overflow: TextOverflow.ellipsis)),
            Text(_timeWords(clockTime), style: TextStyle(color: context.palette.soft)),
          ],
        ),
      ),
    );
  }

  /// Like "8:10 pm", and the day when it is not today there.
  String _timeWords(DateTime clockTime) {
    final time = TimeWords.of(data.settings.timeFormat).time(clockTime);
    final day = dayOf(clockTime);
    if (day.isAfter(data.today)) return '$time, tomorrow';
    if (day.isBefore(data.today)) return '$time, yesterday';
    return time;
  }
}
