// The question when two people, or two devices, changed the same thing.
import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import '../data/days.dart';
import '../data/models.dart';
import '../data/pending_change.dart';
import '../data/text_marks.dart';
import 'dates.dart';
import 'editor_rows.dart';
import 'look.dart';
import 'repeat_words.dart';
import 'widgets.dart';

/// Shows both versions, and does what the person picks. Closing the question
/// in another way leaves it for later, and returns false.
Future<bool> askAboutConflict(BuildContext context, CalendarData data, PendingChange change) async {
  final keepsMine = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _ConflictQuestion(change: change, settings: data.settings),
  );
  if (keepsMine == null) return false;
  if (keepsMine) {
    await data.keepMine(change);
  } else {
    await data.keepTheirs(change);
  }
  return true;
}

class _ConflictQuestion extends StatelessWidget {
  const _ConflictQuestion({required this.change, required this.settings});

  final PendingChange change;
  final Settings settings;

  @override
  Widget build(BuildContext context) {
    final conflict = change.conflict!;
    final theirs = conflict.event;
    final mine = change.applyToEvent(theirs, change.scope?.recurrenceId);
    final isDeleted = conflict.isDeleted;
    return AlertDialog(
      backgroundColor: context.palette.bg,
      title: Text(
        isDeleted ? 'This event was deleted elsewhere' : 'This event was changed elsewhere',
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            _Version(name: 'Yours', event: mine, other: theirs, settings: settings),
            if (!isDeleted)
              _Version(name: 'Theirs', event: theirs, other: mine, settings: settings),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(isDeleted ? 'Leave deleted' : 'Keep theirs'),
        ),
        AccentButton(
          label: isDeleted ? 'Restore with my change' : 'Keep mine',
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
    );
  }
}

/// One version, in short. What the other one has different is in bold.
class _Version extends StatelessWidget {
  const _Version({
    required this.name,
    required this.event,
    required this.other,
    required this.settings,
  });

  final String name;
  final Event event;
  final Event other;
  final Settings settings;

  @override
  Widget build(BuildContext context) {
    final lines = _describe(event);
    final otherLines = _describe(other);
    return EditorCard(
      rows: [
        Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                name,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: context.palette.soft,
                ),
              ),
              for (final line in lines)
                Text(
                  line,
                  style: TextStyle(
                    fontWeight: otherLines.contains(line) ? FontWeight.w400 : FontWeight.w800,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  List<String> _describe(Event event) => [
    event.title.isEmpty ? '(No title)' : event.title,
    _describeTime(event),
    if (event.rrule != null) repeatWords(event.rrule!, readDayOrClockTime(event.start)),
    if (event.location.isNotEmpty) event.location,
    if (event.videoLink.isNotEmpty) event.videoLink,
    if (event.description.isNotEmpty) withoutMarks(event.description),
  ];

  String _describeTime(Event event) {
    final start = readDayOrClockTime(event.start);
    final end = readDayOrClockTime(event.end);
    final timeWords = TimeWords.of(settings.timeFormat);
    final timeZone = event.timeZone;
    final isElsewhere = timeZone != null && timeZone != settings.timeZone;
    final zone = isElsewhere ? ' in ${zoneWords(timeZone)}' : '';
    return '${timeWords.dayAndTime(start, end, allDay: event.allDay)}$zone';
  }
}
