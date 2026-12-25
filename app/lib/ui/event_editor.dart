// The page where a person fills in an event, new or not.
import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import '../data/days.dart';
import '../data/event_draft.dart';
import '../data/models.dart';
import 'dates.dart';
import 'editor_rows.dart';
import 'event_colours.dart';
import 'look.dart';
import 'pickers.dart';
import 'widgets.dart';
import 'zone_picker.dart';

/// A draft for a new event, from [start] and as long as the settings say.
EventDraft newDraft(CalendarData data, DateTime start, {bool allDay = false}) => EventDraft(
  calendarId: data.defaultCalendar?.id ?? '',
  start: start,
  end: allDay ? start : start.add(Duration(minutes: data.settings.eventLengthMinutes)),
  timeZone: data.settings.timeZone,
  allDay: allDay,
);

/// The next half hour on the person's clock, for the create button. It is on
/// [day] when the person looks at another day.
DateTime nextHalfHour(CalendarData data, DateTime day) {
  final sinceMidnight = data.clockNow.difference(data.today).inMinutes;
  return day.add(Duration(minutes: (sinceMidnight ~/ 30 + 1) * 30));
}

/// Opens the editor. [event] is null for a new event.
Future<void> openEditor(BuildContext context, CalendarData data, EventDraft draft, {Event? event}) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => EventEditor(data: data, draft: draft, event: event),
    ),
  );
}

class EventEditor extends StatefulWidget {
  const EventEditor({super.key, required this.data, required this.draft, this.event});

  final CalendarData data;

  /// What the page starts with, and what it changes.
  final EventDraft draft;

  /// The event as it was saved, or null for a new one.
  final Event? event;

  @override
  State<EventEditor> createState() => _EventEditorState();
}

class _EventEditorState extends State<EventEditor> {
  late final _title = TextEditingController(text: _draft.title);
  late final _location = TextEditingController(text: _draft.location);
  late final _description = TextEditingController(text: _draft.description);

  /// What would be saved if the person changed nothing.
  late final Event _untouched;

  /// One id for every try, so a second try can't make a second event.
  late final String _newId = newEventId();

  bool _isSaving = false;

  EventDraft get _draft => widget.draft;

  @override
  void initState() {
    super.initState();
    _untouched = widget.event ?? _draft.toEvent('');
  }

  @override
  void dispose() {
    _title.dispose();
    _location.dispose();
    _description.dispose();
    super.dispose();
  }

  void _readTextFields() {
    _draft.title = _title.text;
    _draft.location = _location.text;
    _draft.description = _description.text;
  }

  Future<void> _save() async {
    if (_isSaving) return;
    _readTextFields();
    final problem = _draft.problem;
    if (problem != null) {
      showMessage(context, problem);
      return;
    }
    setState(() => _isSaving = true);
    final saved = await callHome(context, _send);
    if (!mounted) return;
    if (saved == null) {
      setState(() => _isSaving = false);
      return;
    }
    showMessage(context, 'Saved');
    Navigator.of(context).pop();
  }

  Future<Event> _send() async {
    final event = widget.event;
    if (event == null) return widget.data.createEvent(_draft.toEvent(_newId));
    final changes = _draft.changesFrom(event);
    return changes.isEmpty ? event : widget.data.changeEvent(event, changes);
  }

  /// Turns "All day" on or off. An all-day event has no times to go back to.
  void _setAllDay(bool allDay) {
    final hasTimes = _draft.start != dayOf(_draft.start) || _draft.end != dayOf(_draft.end);
    if (!allDay && !hasTimes) {
      final length = Duration(minutes: widget.data.settings.eventLengthMinutes);
      _draft.takeTimesFrom(nextHalfHour(widget.data, widget.data.today), length);
    }
    setState(() => _draft.allDay = allDay);
  }

  /// Closes the page, after a question when something would be lost.
  Future<void> _close() async {
    _readTextFields();
    if (_draft.changesFrom(_untouched).isNotEmpty) {
      final discards = await askYesOrNo(
        context,
        question: widget.event == null ? 'Discard this event?' : 'Discard your changes?',
        yes: 'Discard',
        no: 'Keep editing',
      );
      if (!discards) return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _close();
    },
    child: Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            _buildBar(),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: _buildFields(),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _buildBar() => Container(
    height: 64,
    padding: const EdgeInsets.fromLTRB(8, 0, 12, 0),
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: context.palette.edge)),
    ),
    child: Row(
      spacing: 4,
      children: [
        IconButton(
          tooltip: 'Close without saving',
          icon: const Icon(Icons.close),
          onPressed: _close,
        ),
        Expanded(
          child: Text(
            widget.event == null ? 'New event' : 'Edit event',
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
        ),
        AccentButton(label: 'Save', onPressed: _isSaving ? null : _save),
      ],
    ),
  );

  Widget _buildFields() => EditorCard(
    rows: [
      _TitleField(controller: _title, startsHere: widget.event == null, onSubmitted: _save),
      _buildStartDay(),
      if (!_draft.allDay) _buildTimes(),
      if (_draft.allDay || dayOf(_draft.end) != dayOf(_draft.start)) _buildEndDay(),
      EditorSwitch(label: 'All day', value: _draft.allDay, onChanged: _setAllDay),
      if (!_draft.allDay) ..._buildZones(),
      EditorText(icon: Icons.place_outlined, hint: 'Add a place', controller: _location),
      _buildCalendar(),
      EditorText(
        icon: Icons.notes,
        hint: 'Add a description',
        controller: _description,
        isLong: true,
      ),
      _buildColour(),
      _buildBusy(),
      _buildVisibility(),
    ],
  );

  Widget _buildStartDay() => EditorRow(
    icon: Icons.schedule,
    label: 'Day',
    onTap: () async {
      final day = await pickDay(context, _draft.start, widget.data);
      if (day != null) setState(() => _draft.moveStartDay(day));
    },
    child: Text(fullDay(_draft.start), style: const TextStyle(fontWeight: FontWeight.w600)),
  );

  Widget _buildEndDay() =>
      EditorRow(label: 'Last day', onTap: _pickEndDay, child: Text('until ${fullDay(_draft.end)}'));

  Future<void> _pickEndDay() async {
    final day = await pickDay(context, _draft.end, widget.data);
    if (day != null) setState(() => _draft.setEndDay(day));
  }

  Widget _buildTimes() {
    final timeWords = TimeWords.of(widget.data.settings.timeFormat);
    final endsOnSameDay = dayOf(_draft.end) == dayOf(_draft.start);
    return EditorRow(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _TimeButton(
              label: 'Starts at ${timeWords.time(_draft.start)}',
              words: timeWords.time(_draft.start),
              onPressed: _pickStartTime,
            ),
            Text('to', style: TextStyle(color: context.palette.soft)),
            _TimeButton(
              label: 'Ends at ${timeWords.time(_draft.end)}',
              words: timeWords.time(_draft.end),
              onPressed: _pickEndTime,
            ),
            if (endsOnSameDay)
              TextButton(onPressed: _pickEndDay, child: const Text('Ends on another day')),
          ],
        ),
      ),
    );
  }

  Future<void> _pickStartTime() async {
    final time = await pickTime(context, _draft.start, widget.data);
    if (time != null) setState(() => _draft.moveStart(dayOf(_draft.start).add(time)));
  }

  Future<void> _pickEndTime() async {
    final time = await pickTime(context, _draft.end, widget.data);
    if (time != null) setState(() => _draft.setEndTime(time));
  }

  List<Widget> _buildZones() {
    final endTimeZone = _draft.endTimeZone;
    return [
      EditorRow(
        icon: Icons.public,
        label: 'Time zone',
        onTap: () async {
          final zone = await pickZone(context, widget.data, _draft.start);
          if (zone != null) setState(() => _draft.timeZone = zone);
        },
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('${zoneWords(_draft.timeZone)} time'),
            if (endTimeZone == null)
              TextButton(onPressed: _pickEndZone, child: const Text('Ends in another zone')),
          ],
        ),
      ),
      if (endTimeZone != null)
        EditorRow(
          label: 'Time zone of the end',
          onTap: _pickEndZone,
          trailing: IconButton(
            tooltip: 'End in the same zone',
            icon: const Icon(Icons.close, size: 18),
            onPressed: () => setState(() => _draft.endTimeZone = null),
          ),
          child: Text('ends in ${zoneWords(endTimeZone)} time'),
        ),
    ];
  }

  Future<void> _pickEndZone() async {
    final zone = await pickZone(context, widget.data, _draft.end);
    if (zone == null) return;
    setState(() => _draft.endTimeZone = zone == _draft.timeZone ? null : zone);
  }

  Calendar? get _calendar {
    for (final calendar in widget.data.calendars) {
      if (calendar.id == _draft.calendarId) return calendar;
    }
    return null;
  }

  Widget _buildCalendar() => EditorChoice<String>(
    mark: ColourMark(colour: _calendar?.colour ?? 'grey'),
    label: 'Calendar',
    value: _draft.calendarId,
    choices: {for (final calendar in widget.data.calendars) calendar.id: calendar.name},
    onChanged: (calendarId) => setState(() => _draft.calendarId = calendarId),
  );

  Widget _buildColour() {
    final colour = _draft.colour;
    return EditorRow(
      icon: Icons.palette_outlined,
      label: 'Colour',
      onTap: () async {
        final choice = await pickColour(context, _draft.colour, _calendar?.colour ?? 'grey');
        if (choice != null) setState(() => _draft.colour = choice.colour);
      },
      trailing: colour == null ? null : ColourMark(colour: colour),
      child: Text(colour == null ? 'Calendar colour' : colourWord(colour)),
    );
  }

  Widget _buildBusy() => EditorChoice<bool>(
    mark: const EditorIcon(Icons.event_busy_outlined),
    label: 'Show as',
    value: _draft.busy,
    choices: const {true: 'Busy', false: 'Free'},
    onChanged: (busy) => setState(() => _draft.busy = busy),
  );

  Widget _buildVisibility() => EditorChoice<String>(
    mark: const EditorIcon(Icons.lock_outline),
    label: 'Who sees it',
    value: _draft.visibility,
    choices: const {'default': 'Default visibility', 'public': 'Public', 'private': 'Private'},
    onChanged: (visibility) => setState(() => _draft.visibility = visibility),
  );
}

class _TitleField extends StatelessWidget {
  const _TitleField({
    required this.controller,
    required this.startsHere,
    required this.onSubmitted,
  });

  final TextEditingController controller;

  /// True puts the cursor here when the page opens.
  final bool startsHere;
  final VoidCallback onSubmitted;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
    child: TextField(
      controller: controller,
      autofocus: startsHere,
      textCapitalization: TextCapitalization.sentences,
      onSubmitted: (_) => onSubmitted(),
      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
      decoration: InputDecoration(
        labelText: 'Title',
        floatingLabelBehavior: FloatingLabelBehavior.always,
        labelStyle: TextStyle(fontWeight: FontWeight.w700, color: context.palette.soft),
        border: InputBorder.none,
        isDense: true,
      ),
    ),
  );
}

/// A time with an edge around it, to change it.
class _TimeButton extends StatelessWidget {
  const _TimeButton({required this.label, required this.words, required this.onPressed});

  /// What a screen reader says.
  final String label;
  final String words;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      label: label,
      button: true,
      excludeSemantics: true,
      onTap: onPressed,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          foregroundColor: palette.ink,
          side: BorderSide(color: palette.edge),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          textStyle: const TextStyle(
            fontFamily: calendarFont,
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
        child: Text(words),
      ),
    );
  }
}
