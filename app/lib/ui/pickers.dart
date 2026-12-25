// Small questions: a day, a time, a colour, yes or no.
import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import 'event_colours.dart';
import 'look.dart';

/// The days that the service takes.
final _firstDay = DateTime(1900);
final _lastDay = DateTime(2200, 12, 31);

/// Asks for a day. Returns null when the person goes back.
Future<DateTime?> pickDay(BuildContext context, DateTime day, CalendarData data) async {
  final firstWeekday = switch (data.settings.weekStart) {
    'saturday' => DateTime.saturday,
    'sunday' => DateTime.sunday,
    _ => DateTime.monday,
  };
  final picked = await showDatePicker(
    context: context,
    initialDate: DateTime(day.year, day.month, day.day),
    currentDate: DateTime(data.today.year, data.today.month, data.today.day),
    firstDate: _firstDay,
    lastDate: _lastDay,
    builder: (context, child) => Localizations.override(
      context: context,
      delegates: [_WeekStartDelegate(firstWeekday % DateTime.daysPerWeek)],
      child: child,
    ),
  );
  if (picked == null) return null;
  return DateTime.utc(picked.year, picked.month, picked.day);
}

/// Makes Flutter's date picker start its weeks on the person's day.
class _WeekStartDelegate extends LocalizationsDelegate<MaterialLocalizations> {
  const _WeekStartDelegate(this.firstDayOfWeekIndex);

  /// From 0 for Sunday, as Flutter counts.
  final int firstDayOfWeekIndex;

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<MaterialLocalizations> load(Locale locale) async => _WeekStart(firstDayOfWeekIndex);

  @override
  bool shouldReload(_WeekStartDelegate old) => old.firstDayOfWeekIndex != firstDayOfWeekIndex;
}

class _WeekStart extends DefaultMaterialLocalizations {
  const _WeekStart(this.firstDayOfWeekIndex);

  @override
  final int firstDayOfWeekIndex;
}

/// Asks for a time of day. Returns null when the person goes back.
Future<Duration?> pickTime(BuildContext context, DateTime clockTime, CalendarData data) async {
  final uses24Hours = data.settings.timeFormat == '24h';
  final picked = await showTimePicker(
    context: context,
    initialTime: TimeOfDay(hour: clockTime.hour, minute: clockTime.minute),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: uses24Hours),
      child: child!,
    ),
  );
  if (picked == null) return null;
  return Duration(hours: picked.hour, minutes: picked.minute);
}

/// What the person chose. A null [colour] is the calendar's own.
class ColourChoice {
  const ColourChoice(this.colour);

  final String? colour;
}

/// Asks for an event's colour. Returns null when the person goes back.
Future<ColourChoice?> pickColour(BuildContext context, String? chosen, String calendarColour) {
  return showDialog<ColourChoice>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Colour'),
      content: SizedBox(
        width: 280,
        child: Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (final colour in lightEventColours.keys)
              ColourDot(
                colour: colour,
                isChosen: colour == chosen,
                onTap: () => Navigator.of(context).pop(ColourChoice(colour)),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(const ColourChoice(null)),
          child: Text('Calendar colour (${colourWord(calendarColour).toLowerCase()})'),
        ),
      ],
    ),
  );
}

/// A round button in a colour, with a tick when it is the chosen one.
class ColourDot extends StatelessWidget {
  const ColourDot({super.key, required this.colour, required this.isChosen, required this.onTap});

  final String colour;
  final bool isChosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colours = eventColours(context, colour);
    return IconButton(
      tooltip: colourWord(colour),
      isSelected: isChosen,
      onPressed: onTap,
      icon: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(color: colours.fill, shape: BoxShape.circle),
        child: isChosen ? Icon(Icons.check, size: 20, color: colours.text) : null,
      ),
    );
  }
}

/// Asks a question with two answers. Going back means [no].
Future<bool> askYesOrNo(
  BuildContext context, {
  required String question,
  required String yes,
  required String no,
}) async {
  final answer = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: context.palette.bg,
      content: Text(question, style: const TextStyle(fontSize: 16)),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(no)),
        TextButton(onPressed: () => Navigator.of(context).pop(true), child: Text(yes)),
      ],
    ),
  );
  return answer ?? false;
}
