// The page where a person fills in an event, new or not.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/calendar_api.dart';
import '../data/calendar_data.dart';
import '../data/days.dart';
import '../data/event_draft.dart';
import '../data/kevin.dart';
import '../data/models.dart';
import '../data/repeat_rule.dart';
import '../data/video_calls.dart';
import 'attachments.dart';
import 'dates.dart';
import 'description_field.dart';
import 'editor_rows.dart';
import 'birthday_editor.dart';
import 'calendar_screen.dart';
import 'event_colours.dart';
import 'find_time.dart';
import 'guest_rows.dart';
import 'invitations.dart';
import 'kevin_help.dart';
import 'look.dart';
import 'new_kind.dart';
import 'pickers.dart';
import 'quick_create.dart';
import 'reminder_rows.dart';
import 'repeat_picker.dart';
import 'repeat_words.dart';
import 'title_suggestions.dart';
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

/// Opens the editor. [event] is null for a new event. [instance] is where the
/// person opened it from. [help] is there when Kevin filled in the draft.
Future<void> openEditor(
  BuildContext context,
  CalendarData data,
  EventDraft draft, {
  Event? event,
  Instance? instance,
  KevinHelp? help,
}) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) =>
          EventEditor(data: data, draft: draft, event: event, instance: instance, help: help),
    ),
  );
}

class EventEditor extends StatefulWidget {
  const EventEditor({
    super.key,
    required this.data,
    required this.draft,
    this.event,
    this.instance,
    this.help,
  });

  final CalendarData data;

  /// What the page starts with, and what it changes.
  final EventDraft draft;

  /// The event as it was saved, or null for a new one.
  final Event? event;

  /// Which time of a repeating event the person opened.
  final Instance? instance;
  final KevinHelp? help;

  @override
  State<EventEditor> createState() => _EventEditorState();
}

class _EventEditorState extends State<EventEditor> {
  late final _title = TextEditingController(text: _draft.title);
  late final _location = TextEditingController(text: _draft.location);
  late final _videoLink = TextEditingController(text: _draft.videoLink);
  late final _description = DescriptionController(text: _draft.description);

  /// A guest that the person is typing.
  final _nextGuest = TextEditingController();

  /// What would be saved if the person changed nothing.
  late final Event _untouched;

  /// One id for every try, so a second try can't make a second event.
  late final String _newId = newEventId();

  bool _isSaving = false;

  /// True while Kevin reads the title.
  bool _isReading = false;

  /// Null when Kevin filled in nothing.
  late KevinHelp? _help = widget.help;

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
    _videoLink.dispose();
    _description.dispose();
    _nextGuest.dispose();
    super.dispose();
  }

  void _readTextFields() {
    _draft.title = _title.text;
    _draft.location = _location.text;
    _draft.videoLink = _videoLink.text.trim();
    _draft.description = _description.text;
  }

  /// Takes a guest who was typed but not added yet. Returns false when the words
  /// are not a whole address.
  bool _takeNextGuest() {
    if (_nextGuest.text.trim().isEmpty) return true;
    final guest = readGuest(_nextGuest.text);
    if (guest == null) {
      showMessage(context, 'Type the whole email address of the guest, or clear it.');
      return false;
    }
    _nextGuest.clear();
    setState(() => _draft.guests = addGuest(_draft.guests, guest));
    return true;
  }

  /// Lets Kevin read the title, and fills in what he read.
  Future<void> _fillIn() async {
    final sentence = _title.text.trim();
    setState(() => _isReading = true);
    final read = await askToFillIn(context, widget.data, sentence);
    if (!mounted) return;
    setState(() {
      _isReading = false;
      if (read == null) return;
      _draft.takeFrom(read);
      _title.text = _draft.title;
      _location.text = _draft.location;
      _help = KevinHelp.typed(sentence, read);
    });
  }

  bool _isGuess(DraftPart part) => _help?.unsure.contains(part) ?? false;

  /// Changes the draft. The person has looked at [part] now.
  void _change(DraftPart part, VoidCallback change) => setState(() {
    change();
    _help?.unsure.remove(part);
  });

  Future<void> _save() async {
    if (_isSaving || _isReading) return;
    _readTextFields();
    final problem = _draft.problem ?? _readVideoLink();
    if (problem != null) {
      showMessage(context, problem);
      return;
    }
    if (!_takeNextGuest()) return;
    final covers = await _askScope();
    if (covers == null || !mounted) return;
    setState(() => _isSaving = true);
    final saved = await callHome(context, () => _send(covers));
    if (!mounted) return;
    if (saved == null) {
      setState(() => _isSaving = false);
      return;
    }
    showSaved(context, saved);
    final navigator = Navigator.of(context);
    navigator.pop();
    // The navigator's context stays when this page closes.
    if (navigator.mounted) await offerToTellGuests(navigator.context, widget.data);
  }

  /// Completes the link of the video call in the draft. Returns what is wrong
  /// with it, or null.
  String? _readVideoLink() {
    final typed = _draft.videoLink;
    final link = typed.isEmpty ? '' : readVideoLink(typed);
    if (link == null) return 'The video call needs an https:// link.';
    _draft.videoLink = link;
    return null;
  }

  /// Goes on with another kind in place of an event.
  void _makeOther(NewKind kind) {
    if (kind == NewKind.task) _makeTask();
    if (kind == NewKind.birthday) _makeBirthday();
  }

  void _makeBirthday() {
    _readTextFields();
    final navigator = Navigator.of(context);
    navigator.pop();
    openNewBirthday(navigator.context, widget.data, _draft);
  }

  /// The draft goes along, so that nothing is lost on the way back.
  void _makeTask() {
    _readTextFields();
    final navigator = Navigator.of(context);
    final screen = MediaQuery.sizeOf(context);
    navigator.pop();
    openQuickCreate(
      navigator.context,
      widget.data,
      _draft,
      screen.center(Offset.zero) & Size.zero,
      isWide: screen.width >= wideLayoutWidth,
      isTask: true,
    );
  }

  Future<Saved> _send(RepeatScope covers) async {
    final event = widget.event;
    if (event == null) return widget.data.createEvent(_draft.toEvent(_newId));
    final changes = _draft.changesFrom(event);
    if (changes.isEmpty) return Saved.atHome;
    // The others of the series stay on their days.
    if (covers == RepeatScope.one && widget.instance?.seriesId != null) changes.remove('rrule');
    return widget.data.changeEvent(event, changes, instance: widget.instance!, covers: covers);
  }

  /// Asks what the change covers when the event repeats. Returns null when the
  /// person goes back.
  Future<RepeatScope?> _askScope() async {
    final event = widget.event;
    if (event == null || widget.instance?.seriesId == null) return RepeatScope.one;
    final changes = _draft.changesFrom(event).keys.toSet();
    if (changes.isEmpty) return RepeatScope.one;
    // Guests are always invited to all of it.
    if (changes.length == 1 && changes.contains('guests')) return RepeatScope.all;
    // One event can't repeat by itself, or leave the calendar of its series.
    final isForSeries = _draft.picksOtherRuleThan(event) || changes.contains('calendar_id');
    final isOnlyColour = changes.length == 1 && changes.contains('colour');
    final fitsRest = _draft.fitsRestOfSeries(event);
    if (isForSeries && !fitsRest) {
      showMessage(context, 'Save the new time first. Then change the rest.');
      return null;
    }
    return askRepeatScope(
      context,
      title: 'Change repeating event',
      action: 'Save',
      choices: [
        if (!isForSeries) RepeatScope.one,
        if (!isOnlyColour && fitsRest) RepeatScope.following,
        if (_draft.fitsWholeSeries(event)) RepeatScope.all,
      ],
    );
  }

  /// Turns "All day" on or off. An all-day event has no times to go back to.
  void _setAllDay(bool allDay) {
    final hasTimes = _draft.start != dayOf(_draft.start) || _draft.end != dayOf(_draft.end);
    setState(() {
      if (!allDay && !hasTimes) {
        final length = Duration(minutes: widget.data.settings.eventLengthMinutes);
        _draft.takeTimesFrom(nextHalfHour(widget.data, widget.data.today), length);
      } else {
        _draft.setAllDay(allDay);
      }
      // They mean something else now.
      _draft.reminders = null;
      _help?.unsure.removeAll([DraftPart.start, DraftPart.end]);
    });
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
    child: CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): _save,
        const SingleActivator(LogicalKeyboardKey.keyS, meta: true): _save,
      },
      // A new event starts in its title, and an old one here, so the keys work.
      child: Focus(autofocus: widget.event != null, child: _buildPage()),
    ),
  );

  Widget _buildPage() => Scaffold(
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
                  child: _buildForm(),
                ),
              ),
            ),
          ),
        ],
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
        AccentButton(label: 'Save', onPressed: _isSaving || _isReading ? null : _save),
      ],
    ),
  );

  Widget _buildForm() {
    final help = _help;
    if (help == null) return _buildFields();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        KevinNote(source: help.source),
        _buildFields(),
        const SmallText('Nothing is on your calendar until you tap Save.'),
      ],
    );
  }

  /// Says under [child] when Kevin guessed it.
  Widget _markGuess(DraftPart part, Widget child) {
    if (!_isGuess(part)) return child;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 2,
        children: [child, GuessWords(part)],
      ),
    );
  }

  bool get _offersKevin => widget.event == null && _help == null && widget.data.settings.kevin;

  /// The others keep nothing of what Kevin read but the title and the start.
  bool get _offersOtherKinds => widget.event == null && _help == null;

  Widget _buildFields() => EditorCard(
    rows: [
      if (_offersOtherKinds)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: NewKindPicker(
            picked: NewKind.event,
            offersTask: widget.data.canAddTasks,
            onChanged: _makeOther,
          ),
        ),
      TitleSuggestions(
        data: widget.data,
        controller: _title,
        field: _TitleField(
          controller: _title,
          startsHere: widget.event == null,
          isGuess: _isGuess(DraftPart.title),
          onChanged: () => _change(DraftPart.title, () {}),
          onSubmitted: _save,
        ),
      ),
      if (_offersKevin) FillInRow(isReading: _isReading, onTap: _fillIn),
      _buildStartDay(),
      if (!_draft.allDay) _buildTimes(),
      if (_draft.allDay || dayOf(_draft.end) != dayOf(_draft.start)) _buildEndDay(),
      EditorSwitch(label: 'All day', value: _draft.allDay, onChanged: _setAllDay),
      if (!_draft.allDay) ..._buildZones(),
      // An occurrence that was changed by itself has no rule of its own.
      if (widget.event?.seriesId == null) _buildRepeat(),
      EditorText(
        icon: Icons.place_outlined,
        hint: 'Add a place',
        controller: _location,
        below: _isGuess(DraftPart.location) ? const GuessWords(DraftPart.location) : null,
        onChanged: () => _change(DraftPart.location, () {}),
      ),
      if (_canInvite)
        GuestRows(
          data: widget.data,
          guests: _draft.guests,
          controller: _nextGuest,
          onChanged: (guests) => setState(() => _draft.guests = guests),
          onFindTime: _draft.allDay || _draft.guests.isEmpty ? null : _findTime,
        ),
      _buildCalendar(),
      _buildReminders(),
      _buildVideoCall(),
      DescriptionField(controller: _description),
      AttachmentRows(
        api: widget.data.api,
        attachments: _draft.attachments,
        onChanged: (attachments) => setState(() => _draft.attachments = attachments),
      ),
      _buildColour(),
      _buildBusy(),
      _buildVisibility(),
    ],
  );

  /// Only the organizer says who is invited.
  bool get _canInvite => widget.event?.canInvite ?? true;

  /// Lets the person pick a time that suits the guests. It is in their own zone.
  Future<void> _findTime() async {
    final ownTimes = await callHome(context, () async {
      final start = await widget.data.toOwnClock(_draft.start, _draft.timeZone);
      final endTimeZone = _draft.endTimeZone ?? _draft.timeZone;
      return (start: start, end: await widget.data.toOwnClock(_draft.end, endTimeZone));
    });
    if (ownTimes == null || !mounted) return;
    final length = ownTimes.end.difference(ownTimes.start);
    final start = await findTime(
      context,
      widget.data,
      guests: _draft.guests,
      start: ownTimes.start,
      length: length,
      withoutEventId: widget.event?.invitationId,
    );
    if (start == null) return;
    setState(() {
      _draft
        ..timeZone = widget.data.settings.timeZone
        ..endTimeZone = null
        ..start = start
        ..end = start.add(length);
      _help?.unsure.removeAll([DraftPart.day, DraftPart.start, DraftPart.end]);
    });
  }

  Widget _buildStartDay() => EditorRow(
    icon: Icons.schedule,
    label: 'Day',
    onTap: () async {
      final day = await pickDay(context, _draft.start, widget.data);
      if (day != null) _change(DraftPart.day, () => _draft.moveStartDay(day));
    },
    child: _markGuess(
      DraftPart.day,
      Text(fullDay(_draft.start), style: const TextStyle(fontWeight: FontWeight.w600)),
    ),
  );

  Widget _buildEndDay() =>
      EditorRow(label: 'Last day', onTap: _pickEndDay, child: Text('until ${fullDay(_draft.end)}'));

  Future<void> _pickEndDay() async {
    final day = await pickDay(context, _draft.end, widget.data);
    if (day != null) _change(DraftPart.end, () => _draft.setEndDay(day));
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
              isGuess: _isGuess(DraftPart.start),
              onPressed: _pickStartTime,
            ),
            Text('to', style: TextStyle(color: context.palette.soft)),
            _TimeButton(
              label: 'Ends at ${timeWords.time(_draft.end)}',
              words: timeWords.time(_draft.end),
              isGuess: _isGuess(DraftPart.end),
              onPressed: _pickEndTime,
            ),
            for (final part in [DraftPart.start, DraftPart.end])
              if (_isGuess(part)) GuessWords(part),
            if (endsOnSameDay)
              TextButton(onPressed: _pickEndDay, child: const Text('Ends on another day')),
          ],
        ),
      ),
    );
  }

  Future<void> _pickStartTime() async {
    final time = await pickTime(context, _draft.start, widget.data);
    if (time == null) return;
    _change(DraftPart.start, () => _draft.moveStart(dayOf(_draft.start).add(time)));
  }

  Future<void> _pickEndTime() async {
    final time = await pickTime(context, _draft.end, widget.data);
    if (time != null) _change(DraftPart.end, () => _draft.setEndTime(time));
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

  Widget _buildRepeat() {
    final rrule = _draft.rrule;
    return MenuAnchor(
      menuChildren: [
        MenuItemButton(
          onPressed: () => _change(DraftPart.repeat, () => _draft.rrule = null),
          child: const Text("Doesn't repeat"),
        ),
        for (final rule in listCommonRules(_draft.start))
          MenuItemButton(
            onPressed: () => _change(DraftPart.repeat, () => _draft.rrule = rule.write()),
            // The words wrap when they are wider than a phone.
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width - 80),
              child: Text(repeatWords(rule.write(), _draft.start)),
            ),
          ),
        MenuItemButton(onPressed: _pickOwnRule, child: const Text('Custom…')),
      ],
      builder: (context, menu, _) => EditorRow(
        icon: Icons.repeat,
        label: 'Repeat',
        onTap: () => menu.isOpen ? menu.close() : menu.open(),
        trailing: const EditorIcon(Icons.keyboard_arrow_down),
        child: _markGuess(
          DraftPart.repeat,
          Text(rrule == null ? "Doesn't repeat" : repeatWords(rrule, _draft.start)),
        ),
      ),
    );
  }

  Future<void> _pickOwnRule() async {
    final rrule = _draft.rrule;
    final oldRule = rrule == null ? null : RepeatRule.read(rrule);
    final rule = await pickRepeatRule(context, widget.data, _draft.start, oldRule);
    if (rule != null) _change(DraftPart.repeat, () => _draft.rrule = rule.write());
  }

  Calendar? get _calendar => widget.data.findCalendar(_draft.calendarId);

  Widget _buildVideoCall() {
    final site = widget.data.videoCallSite;
    return ListenableBuilder(
      listenable: _videoLink,
      builder: (context, _) => EditorText(
        icon: Icons.videocam_outlined,
        hint: 'Add a video call link',
        controller: _videoLink,
        isAddress: true,
        trailing: site == null || _videoLink.text.isNotEmpty
            ? null
            : TextButton(
                onPressed: () => _videoLink.text = makeVideoLink(site),
                child: const Text('New call'),
              ),
      ),
    );
  }

  Widget _buildCalendar() => EditorChoice<String>(
    mark: ColourMark(colour: _calendar?.colour ?? 'grey'),
    label: 'Calendar',
    value: _draft.calendarId,
    choices: {for (final calendar in widget.data.changeableCalendars) calendar.id: calendar.name},
    onChanged: (calendarId) => setState(() => _draft.calendarId = calendarId),
  );

  Widget _buildReminders() {
    final calendar = _calendar;
    final fromCalendar = _draft.allDay ? calendar?.allDayReminders : calendar?.reminders;
    return ReminderRows(
      reminders: _draft.reminders ?? fromCalendar ?? const [],
      allDay: _draft.allDay,
      timeWords: TimeWords.of(widget.data.settings.timeFormat),
      onChanged: (reminders) => setState(() => _draft.reminders = reminders),
    );
  }

  Widget _buildColour() {
    final colour = _draft.colour;
    return EditorRow(
      icon: Icons.palette_outlined,
      label: 'Colour',
      onTap: () async {
        final choice = await pickColour(
          context,
          _draft.colour,
          calendarColour: _calendar?.colour ?? 'grey',
        );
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
    required this.isGuess,
    required this.onChanged,
    required this.onSubmitted,
  });

  final TextEditingController controller;

  /// True puts the cursor here when the page opens.
  final bool startsHere;

  /// True when Kevin was not sure of it.
  final bool isGuess;
  final VoidCallback onChanged;
  final VoidCallback onSubmitted;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
    child: TextField(
      controller: controller,
      autofocus: startsHere,
      // A click on a suggestion takes a browser's focus away for a moment.
      selectAllOnFocus: false,
      textCapitalization: TextCapitalization.sentences,
      onChanged: (_) => onChanged(),
      onSubmitted: (_) => onSubmitted(),
      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
      decoration: InputDecoration(
        labelText: 'Title',
        floatingLabelBehavior: FloatingLabelBehavior.always,
        labelStyle: TextStyle(fontWeight: FontWeight.w700, color: context.palette.soft),
        helper: isGuess ? const GuessWords(DraftPart.title) : null,
        border: InputBorder.none,
        isDense: true,
      ),
    ),
  );
}

/// A time with an edge around it, to change it.
class _TimeButton extends StatelessWidget {
  const _TimeButton({
    required this.label,
    required this.words,
    required this.isGuess,
    required this.onPressed,
  });

  /// What a screen reader says.
  final String label;
  final String words;

  /// True when Kevin was not sure of it.
  final bool isGuess;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final button = _buildButton(palette);
    return Semantics(
      label: label,
      button: true,
      excludeSemantics: true,
      onTap: onPressed,
      child: isGuess ? GuessOutline(child: button) : button,
    );
  }

  Widget _buildButton(CalPalette palette) => OutlinedButton(
    onPressed: onPressed,
    style: OutlinedButton.styleFrom(
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      foregroundColor: palette.ink,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      minimumSize: const Size(0, 44),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      textStyle: const TextStyle(
        fontFamily: calendarFont,
        fontSize: 15,
        fontWeight: FontWeight.w600,
      ),
    ).copyWith(side: buttonEdge(palette, palette.edge)),
    child: Text(words),
  );
}
