import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import '../data/days.dart';
import '../data/event_draft.dart';
import '../platform/kevin_tasks.dart';
import 'birthday_editor.dart';
import 'dates.dart';
import 'editor_rows.dart';
import 'event_editor.dart';
import 'kevin_help.dart';
import 'look.dart';
import 'new_kind.dart';
import 'pickers.dart';
import 'popover.dart';
import 'title_suggestions.dart';
import 'widgets.dart';

/// Asks only for a title, for an event or a task at the time that was tapped: next to
/// [place] on a wide screen, or at the bottom of a phone.
Future<void> openQuickCreate(
  BuildContext context,
  CalendarData data,
  EventDraft draft,
  Rect place, {
  required bool isWide,
  bool isTask = false,
}) {
  final quickCreate = QuickCreate(data: data, draft: draft, isTask: isTask);
  if (isWide) return showPopover(context, place, (_) => quickCreate);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.palette.card,
    builder: (context) => Padding(
      // Stays above the keyboard.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(child: quickCreate),
    ),
  );
}

class QuickCreate extends StatefulWidget {
  const QuickCreate({super.key, required this.data, required this.draft, this.isTask = false});

  final CalendarData data;

  /// A task takes only the title, the day and the start from it. All day means that it
  /// has no time.
  final EventDraft draft;

  /// Whether it starts as a task.
  final bool isTask;

  @override
  State<QuickCreate> createState() => _QuickCreateState();
}

class _QuickCreateState extends State<QuickCreate> {
  late final _title = TextEditingController(text: _draft.title);
  late bool _isTask = widget.isTask;

  /// One id for every try, so a second try can't make a second event or task.
  late final String _newId = newEventId();

  bool _isSaving = false;

  /// True while Kevin reads what was typed.
  bool _isReading = false;

  EventDraft get _draft => widget.draft;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_isSaving || _isReading) return;
    if (_isTask) return _saveTask();
    _draft.title = _title.text;
    setState(() => _isSaving = true);
    final event = _draft.toEvent(_newId);
    final saved = await callHome(context, () => widget.data.createEvent(event));
    if (!mounted) return;
    if (saved == null) {
      setState(() => _isSaving = false);
      return;
    }
    if (saved == Saved.onPhone) showSaved(context, saved);
    Navigator.of(context).pop();
  }

  Future<void> _saveTask() async {
    final title = _title.text.trim();
    if (title.isEmpty) {
      showMessage(context, 'Give the task a title.');
      return;
    }
    setState(() => _isSaving = true);
    final time = _draft.allDay ? null : writeTimeOfDay(_draft.start);
    final isAdded = await callHome(context, () async {
      await widget.data.addTask(title, dayOf(_draft.start), time, key: _newId);
      return true;
    });
    if (isAdded != null) tellKevinTasks();
    if (!mounted) return;
    if (isAdded == null) {
      setState(() => _isSaving = false);
      return;
    }
    showMessage(context, 'Task added');
    Navigator.of(context).pop();
  }

  Future<void> _pickTaskDay() async {
    final day = await pickDay(context, _draft.start, widget.data);
    if (day != null && mounted) setState(() => _draft.moveStartDay(day));
  }

  Future<void> _pickTaskTime() async {
    final suggested = _draft.allDay ? nextHalfHour(widget.data, widget.data.today) : _draft.start;
    final time = await pickTime(context, suggested, widget.data);
    if (time == null || !mounted) return;
    final length = Duration(minutes: widget.data.settings.eventLengthMinutes);
    setState(() => _draft.takeTimesFrom(dayOf(_draft.start).add(time), length));
  }

  /// Lets Kevin read the words, and opens the editor with what he read.
  Future<void> _fillIn() async {
    final sentence = _title.text.trim();
    setState(() => _isReading = true);
    final read = await askToFillIn(context, widget.data, sentence);
    if (!mounted) return;
    setState(() => _isReading = false);
    if (read == null) return;
    _draft.takeFrom(read);
    _showEditor(help: KevinHelp.typed(sentence, read));
  }

  /// A birthday has a page of its own, because it asks for other things.
  void _pickKind(NewKind kind) {
    if (kind != NewKind.birthday) {
      setState(() => _isTask = kind == NewKind.task);
      return;
    }
    _draft.title = _title.text;
    final navigator = Navigator.of(context);
    navigator.pop();
    openNewBirthday(navigator.context, widget.data, _draft);
  }

  void _openEditor() {
    _draft.title = _title.text;
    _showEditor();
  }

  void _showEditor({KevinHelp? help}) {
    final navigator = Navigator.of(context);
    navigator.pop();
    openEditor(navigator.context, widget.data, _draft, help: help);
  }

  @override
  Widget build(BuildContext context) {
    final isBusy = _isSaving || _isReading;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NewKindPicker(
          picked: _isTask ? NewKind.task : NewKind.event,
          offersTask: widget.data.canAddTasks || _isTask,
          onChanged: _pickKind,
        ),
        TitleSuggestions(
          data: widget.data,
          controller: _title,
          // They come from events.
          isOn: !_isTask,
          field: _buildTitle(),
        ),
        if (_isTask) ..._buildTaskRows() else ..._buildEventRows(),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            spacing: 8,
            children: [
              if (!_isTask)
                TextButton(
                  onPressed: isBusy ? null : _openEditor,
                  child: const Text('More options'),
                ),
              AccentButton(label: 'Save', onPressed: isBusy ? null : _save),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTitle() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
    child: TextField(
      controller: _title,
      autofocus: true,
      // A click on a suggestion takes a browser's focus away for a moment.
      selectAllOnFocus: false,
      textCapitalization: TextCapitalization.sentences,
      onSubmitted: (_) => _save(),
      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
      decoration: const InputDecoration(hintText: 'Add a title'),
    ),
  );

  List<Widget> _buildEventRows() => [
    if (widget.data.settings.kevin) FillInRow(isReading: _isReading, onTap: _fillIn),
    EditorRow(icon: Icons.schedule, child: Text(_when())),
    EditorChoice<String>(
      mark: ColourMark(colour: _colour()),
      label: 'Calendar',
      value: _draft.calendarId,
      choices: {for (final calendar in widget.data.changeableCalendars) calendar.id: calendar.name},
      onChanged: (calendarId) => setState(() => _draft.calendarId = calendarId),
    ),
  ];

  List<Widget> _buildTaskRows() {
    final timeWords = TimeWords.of(widget.data.settings.timeFormat);
    return [
      EditorRow(
        icon: Icons.calendar_today_outlined,
        label: 'Day',
        onTap: _pickTaskDay,
        child: Text(fullDay(_draft.start)),
      ),
      EditorRow(
        icon: Icons.schedule,
        label: 'Time',
        onTap: _pickTaskTime,
        trailing: _draft.allDay
            ? null
            : IconButton(
                tooltip: 'Remove the time',
                icon: const Icon(Icons.close, size: 18),
                onPressed: () => setState(() => _draft.setAllDay(true)),
              ),
        child: Text(_draft.allDay ? 'Add a time' : timeWords.time(_draft.start)),
      ),
    ];
  }

  String _when() {
    final day = fullDay(_draft.start);
    if (_draft.allDay) return day;
    final timeWords = TimeWords.of(widget.data.settings.timeFormat);
    if (dayOf(_draft.start) == dayOf(_draft.end)) {
      return '$day, ${timeWords.range(_draft.start, _draft.end)}';
    }
    final start = timeWords.shortDayAndTime(_draft.start);
    return '$start to ${timeWords.shortDayAndTime(_draft.end)}';
  }

  String _colour() {
    for (final calendar in widget.data.calendars) {
      if (calendar.id == _draft.calendarId) return calendar.colour;
    }
    return 'grey';
  }
}
