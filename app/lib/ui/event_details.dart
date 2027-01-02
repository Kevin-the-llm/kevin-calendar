import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/birthdays.dart';
import '../data/calendar_api.dart';
import '../data/calendar_data.dart';
import '../data/days.dart';
import '../data/event_draft.dart';
import '../data/models.dart';
import '../data/reminders.dart';
import '../data/video_calls.dart';
import 'attachments.dart';
import 'birthday_editor.dart';
import 'dates.dart';
import 'event_changes.dart';
import 'event_colours.dart';
import 'event_editor.dart';
import 'export.dart';
import 'guest_list.dart';
import 'invitations.dart';
import 'links.dart';
import 'look.dart';
import 'popover.dart';
import 'reminder_rows.dart';
import 'reminder_words.dart';
import 'repeat_words.dart';
import 'task_details.dart';
import 'widgets.dart';

/// Shows an event or a task: next to [place] on a wide screen, or over the whole screen
/// on a phone.
Future<void> showEventDetails(
  BuildContext context,
  CalendarData data,
  CalendarEntry entry,
  Rect place, {
  required bool isWide,
}) {
  final details = entry.isTask
      ? TaskDetails(data: data, entry: entry)
      : EventDetails(data: data, entry: entry);
  if (isWide) {
    return showPopover(context, place, (_) => SingleChildScrollView(child: details));
  }
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        body: SafeArea(child: SingleChildScrollView(child: details)),
      ),
    ),
  );
}

/// Everything about an event, to read.
class EventDetails extends StatefulWidget {
  const EventDetails({super.key, required this.data, required this.entry});

  final CalendarData data;
  final CalendarEntry entry;

  @override
  State<EventDetails> createState() => _EventDetailsState();
}

class _EventDetailsState extends State<EventDetails> {
  /// Null until it is loaded. The entry fills most of the screen until then.
  Event? _event;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final event = await callHome(context, () => widget.data.event(widget.entry.instance));
    if (event != null && mounted) setState(() => _event = event);
  }

  /// Opens the editor in place of this. A [copy] becomes a new event.
  Future<void> _edit(Event event, {bool copy = false}) async {
    if (event.isBirthday) return _editBirthday(copy: copy);
    final navigator = Navigator.of(context);
    final draft = EventDraft.of(event, ownTimeZone: widget.data.settings.timeZone);
    final ownCalendar = widget.data.defaultCalendar;
    if (!widget.entry.canChange && ownCalendar != null) draft.calendarId = ownCalendar.id;
    // Someone else's guests stay theirs.
    if (copy) {
      draft.guests = [
        if (event.canInvite)
          for (final guest in event.guests) guest.invitedAnew(),
      ];
    }
    navigator.pop();
    openEditor(
      navigator.context,
      widget.data,
      draft,
      event: copy ? null : event,
      instance: widget.entry.instance,
    );
  }

  /// A birthday is edited as a whole, so this needs the day that it starts on.
  Future<void> _editBirthday({required bool copy}) async {
    final instance = widget.entry.instance;
    final birthday = await callHome(context, () => widget.data.event(instance, isWhole: true));
    if (birthday == null || !mounted) return;
    final navigator = Navigator.of(context);
    final draft = EventDraft.of(birthday, ownTimeZone: widget.data.settings.timeZone);
    final ownCalendar = widget.data.defaultCalendar;
    if (!widget.entry.canChange && ownCalendar != null) draft.calendarId = ownCalendar.id;
    navigator.pop();
    await openBirthdayEditor(
      navigator.context,
      widget.data,
      draft,
      birthday: copy ? null : birthday,
      instance: instance,
    );
  }

  /// Closes this and asks for new times, over the screen behind it.
  void _changeTimes(
    Future<void> Function(BuildContext context, CalendarData data, CalendarEntry entry) ask,
  ) {
    final navigator = Navigator.of(context);
    navigator.pop();
    ask(navigator.context, widget.data, widget.entry);
  }

  Widget _buildMore() => MenuAnchor(
    menuChildren: [
      MenuItemButton(onPressed: () => _changeTimes(askAndMove), child: const Text('Move…')),
      MenuItemButton(
        onPressed: () => _changeTimes(askAndChangeLength),
        child: const Text('Change length…'),
      ),
    ],
    builder: (context, menu, _) => IconButton(
      tooltip: 'More',
      icon: const Icon(Icons.more_vert),
      onPressed: () => menu.isOpen ? menu.close() : menu.open(),
    ),
  );

  Future<void> _delete() async {
    final navigator = Navigator.of(context);
    // The navigator's context stays when this closes, so the question goes on
    // top of this, and a failed undo has somewhere to say so.
    final isDeleted = await deleteEntry(navigator.context, widget.data, widget.entry.instance);
    if (isDeleted && mounted) navigator.pop();
  }

  Future<void> _tellGuests(Event event) async {
    await tellGuests(context, widget.data, event.invitationId);
    if (mounted) await _load();
  }

  /// Reminders are the person's own, also for an event that they can't change.
  Future<void> _changeReminders(Event event) async {
    final entry = widget.entry;
    final oldReminders = reminderMinutesOf(entry);
    final reminders = await askReminders(
      context,
      oldReminders,
      allDay: event.allDay,
      timeWords: TimeWords.of(widget.data.settings.timeFormat),
    );
    if (reminders == null || !mounted) return;
    final saved = await callHome(
      context,
      () => widget.data.changeEvent(
        event,
        {'reminders': reminders},
        instance: entry.instance,
        covers: RepeatScope.all,
      ),
    );
    if (saved == null || !mounted) return;
    showSaved(context, saved);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        if (widget.entry.canChange) ...{
          const SingleActivator(LogicalKeyboardKey.keyE): () => _whenLoaded(_edit),
          const SingleActivator(LogicalKeyboardKey.delete): () => _whenLoaded((_) => _delete()),
          const SingleActivator(LogicalKeyboardKey.backspace): () => _whenLoaded((_) => _delete()),
        },
      },
      child: Focus(autofocus: true, child: _buildDetails(context)),
    );
  }

  void _whenLoaded(ValueChanged<Event> action) {
    final event = _event;
    if (event != null) action(event);
  }

  Widget _buildDetails(BuildContext context) {
    final entry = widget.entry;
    final event = _event;
    final timeWords = TimeWords.of(widget.data.settings.timeFormat);
    final videoCall = event == null ? null : findVideoCall(event);
    final otherZoneTime = event == null ? null : _otherZoneTime(event, timeWords);
    final isBirthday = entry.instance.isBirthday;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 8, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              // They need the whole event, so they wait until it is loaded.
              if (entry.canChange)
                IconButton(
                  tooltip: 'Edit',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: event == null ? null : () => _edit(event),
                )
              else
                IconButton(
                  tooltip: 'Change reminders',
                  icon: const Icon(Icons.edit_notifications_outlined),
                  onPressed: event == null ? null : () => _changeReminders(event),
                ),
              if (!entry.instance.detailsHidden)
                IconButton(
                  tooltip: 'Duplicate',
                  icon: const Icon(Icons.copy_outlined),
                  onPressed: event == null ? null : () => _edit(event, copy: true),
                ),
              if (entry.canChange)
                IconButton(
                  tooltip: 'Delete',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: event == null ? null : _delete,
                ),
              if (entry.canMove) _buildMore(),
              IconButton(
                tooltip: 'Close',
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          _DetailRow(
            mark: _ColourSquare(eventColours(context, entry.colour).fill),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText(
                  entry.title,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    decoration: entry.instance.isCancelled ? TextDecoration.lineThrough : null,
                  ),
                ),
                const SizedBox(height: 4),
                Text(timeWords.entryDayAndTime(entry)),
                if (otherZoneTime != null)
                  Text(otherZoneTime, style: TextStyle(color: context.palette.soft)),
              ],
            ),
          ),
          if (entry.instance.isCancelled)
            const _DetailRow(
              mark: _DetailIcon(Icons.event_busy_outlined),
              child: Text('The organizer cancelled it.'),
            )
          else if (event?.myAnswer != null)
            _DetailRow(
              mark: const _DetailIcon(Icons.mail_outline),
              child: InvitationQuestion(data: widget.data, event: event!, onAnswered: _load),
            ),
          if (entry.instance.isWaiting)
            _DetailRow(
              mark: const _DetailIcon(Icons.schedule_send_outlined),
              child: Text(
                event?.rrule != null && entry.instance.seriesId == null
                    ? "Not sent yet. It repeats once home can be reached."
                    : "Not sent yet. It's sent when home can be reached.",
              ),
            ),
          if (isBirthday)
            _DetailRow(
              mark: const _DetailIcon(Icons.cake_outlined),
              child: Text((event == null ? null : ageInWords(event)) ?? 'Birthday, every year'),
            )
          else if (event?.rrule != null)
            _DetailRow(
              mark: const _DetailIcon(Icons.repeat),
              child: Text(repeatWords(event!.rrule!, entry.start)),
            ),
          if (videoCall != null)
            _DetailRow(
              mark: const _DetailIcon(Icons.videocam_outlined),
              child: Align(
                alignment: Alignment.centerLeft,
                child: FilledButton(
                  onPressed: () => askAndOpenLink(context, videoCall),
                  child: const Text('Join video call'),
                ),
              ),
            ),
          if (entry.instance.location.isNotEmpty)
            _DetailRow(
              mark: const _DetailIcon(Icons.place_outlined),
              child: LinkedText(entry.instance.location, isPlace: true),
            ),
          if (event != null && event.guests.isNotEmpty)
            _DetailRow(
              mark: const _DetailIcon(Icons.people_outline),
              child: GuestList(event: event, onTell: () => _tellGuests(event)),
            ),
          if (event != null && event.description.isNotEmpty)
            _DetailRow(mark: const _DetailIcon(Icons.notes), child: LinkedText(event.description)),
          for (final attachment in event?.attachments ?? const <Attachment>[])
            _DetailRow(
              mark: const _DetailIcon(Icons.attach_file),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  style: TextButton.styleFrom(padding: EdgeInsets.zero),
                  onPressed: () =>
                      exportFile(context, () => widget.data.api.downloadFile(attachment)),
                  child: Text('${attachment.name} (${fileSizeWords(attachment.size)})'),
                ),
              ),
            ),
          _DetailRow(
            mark: const _DetailIcon(Icons.calendar_today_outlined),
            child: Text(entry.calendar.name),
          ),
          _DetailRow(
            mark: const _DetailIcon(Icons.notifications_none),
            child: Text(
              remindersInWords(reminderMinutesOf(entry), timeWords, allDay: entry.instance.allDay),
            ),
          ),
        ],
      ),
    );
  }

  /// The times as they were typed, when they were typed in another zone.
  String? _otherZoneTime(Event event, TimeWords timeWords) {
    final startZone = event.timeZone;
    final endZone = event.endTimeZone ?? startZone;
    final ownZone = widget.data.settings.timeZone;
    if (startZone == null || endZone == null) return null;
    if (startZone == ownZone && endZone == ownZone) return null;
    final start = readDayOrClockTime(event.start);
    final end = readDayOrClockTime(event.end);
    if (startZone == endZone) {
      return '${timeWords.range(start, end)} in ${zoneWords(startZone)}';
    }
    return '${timeWords.time(start)} in ${zoneWords(startZone)} to '
        '${timeWords.time(end)} in ${zoneWords(endZone)}';
  }
}

/// A row with a sign on the left and words beside it.
class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.mark, required this.child});

  final Widget mark;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14, right: 12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 36,
          child: Align(alignment: Alignment.topLeft, child: mark),
        ),
        Expanded(
          child: DefaultTextStyle.merge(style: const TextStyle(fontSize: 15), child: child),
        ),
      ],
    ),
  );
}

class _ColourSquare extends StatelessWidget {
  const _ColourSquare(this.colour);

  final Color colour;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 6, left: 2),
    width: 16,
    height: 16,
    decoration: BoxDecoration(color: colour, borderRadius: BorderRadius.circular(4)),
  );
}

class _DetailIcon extends StatelessWidget {
  const _DetailIcon(this.icon);

  final IconData icon;

  @override
  Widget build(BuildContext context) => Icon(icon, size: 20, color: context.palette.soft);
}
