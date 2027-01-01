// Opening the editor with an event that another Kevin app found in an email.
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import '../data/days.dart';
import '../data/event_draft.dart';
import '../data/event_link.dart';
import '../data/kevin.dart';
import 'event_editor.dart';
import 'kevin_help.dart';
import 'widgets.dart';

/// Opens the editor with what [link] says. Nothing is saved until the person
/// taps Save.
Future<void> openFromLink(BuildContext context, CalendarData data, EventLink link) async {
  final draft = draftFromLink(data, link);
  unawaited(openEditor(context, data, draft, help: _helpFor(link)));
  final isThere = await _isAlreadyThere(data, link);
  if (isThere && context.mounted) {
    showMessage(context, 'Your calendar already has "${link.title}" around this day.');
  }
}

/// The draft of a new event with everything that [link] says.
EventDraft draftFromLink(CalendarData data, EventLink link) {
  final draft = newDraft(data, link.start, allDay: link.allDay)
    ..title = link.title
    ..location = link.location
    ..description = link.description;
  final end = link.end;
  if (link.allDay) {
    if (end != null) draft.end = addDays(end, -1);
    return draft;
  }
  if (end != null) draft.end = end;
  final timeZone = link.timeZone;
  if (timeZone != null) draft.timeZone = timeZone;
  if (link.endTimeZone != draft.timeZone) draft.endTimeZone = link.endTimeZone;
  return draft;
}

/// What the editor says about Kevin, or null when he didn't read the email.
KevinHelp? _helpFor(EventLink link) {
  if (!link.isReadByKevin) return null;
  return KevinHelp(
    link.emailSubject.isEmpty ? 'He read it in an email.' : 'From the email: ${link.emailSubject}',
    unsure: {if (link.end == null) DraftPart.end},
  );
}

/// Whether an event with this title is on the calendar within a day of [link].
/// The days can differ by one when the event is in another time zone.
Future<bool> _isAlreadyThere(CalendarData data, EventLink link) async {
  final day = dayOf(link.start);
  try {
    final found = await data.search(
      link.title,
      firstDay: addDays(day, -1),
      dayAfter: addDays(day, 2),
    );
    final entries = [...found.upcoming, ...found.earlier];
    return entries.any((entry) => entry.title == link.title);
  } on Exception {
    // The person can add the event without this.
    return false;
  }
}
