// Small questions: a day, a time, a colour, yes or no.
import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import 'colour_mixer.dart';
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

/// Asks for a colour. Returns null when the person goes back. An event can also
/// go back to its [calendarColour]. A calendar itself has none.
Future<ColourChoice?> pickColour(BuildContext context, String? chosen, {String? calendarColour}) {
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
            if (chosen != null && isOwnColour(chosen))
              ColourDot(
                colour: chosen,
                isChosen: true,
                onTap: () => Navigator.of(context).pop(ColourChoice(chosen)),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () async {
            final startColour = eventColours(context, chosen ?? calendarColour ?? 'indigo').fill;
            final mixed = await mixColour(context, startColour);
            if (mixed != null && context.mounted) Navigator.of(context).pop(ColourChoice(mixed));
          },
          child: const Text('Mix your own…'),
        ),
        if (calendarColour != null)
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

/// Asks for some words. Returns null when the person goes back.
Future<String?> askText(
  BuildContext context, {
  required String title,
  required String text,
  required String action,
  bool isLong = false,
}) => showDialog<String>(
  context: context,
  builder: (_) => _TextQuestion(title: title, text: text, action: action, isLong: isLong),
);

class _TextQuestion extends StatefulWidget {
  const _TextQuestion({
    required this.title,
    required this.text,
    required this.action,
    required this.isLong,
  });

  final String title;

  /// What the field starts with.
  final String text;

  /// The words on the button.
  final String action;
  final bool isLong;

  @override
  State<_TextQuestion> createState() => _TextQuestionState();
}

class _TextQuestionState extends State<_TextQuestion> {
  late final _controller = TextEditingController(text: widget.text);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _answer() => Navigator.of(context).pop(_controller.text.trim());

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: context.palette.bg,
    title: Text(widget.title),
    content: SizedBox(
      width: 320,
      child: TextField(
        controller: _controller,
        autofocus: true,
        minLines: 1,
        maxLines: widget.isLong ? 6 : 1,
        textCapitalization: TextCapitalization.sentences,
        onSubmitted: widget.isLong ? null : (_) => _answer(),
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
      TextButton(onPressed: _answer, child: Text(widget.action)),
    ],
  );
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
