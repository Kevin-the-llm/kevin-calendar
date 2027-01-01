// The page where a person fills in a birthday, new or not.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/birthdays.dart';
import '../data/calendar_data.dart';
import '../data/event_draft.dart';
import '../data/models.dart';
import 'dates.dart';
import 'editor_rows.dart';
import 'pickers.dart';
import 'reminder_rows.dart';
import 'widgets.dart';

/// The oldest year that the service takes.
const _firstBirthYear = 1900;

/// Opens the page. [birthday] is null for a new one, and else all of its series.
/// [instance] is the year that the person opened it from.
Future<void> openBirthdayEditor(
  BuildContext context,
  CalendarData data,
  EventDraft draft, {
  Event? birthday,
  Instance? instance,
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) =>
        BirthdayEditor(data: data, draft: draft, birthday: birthday, instance: instance),
  ),
);

/// Opens the page for a new birthday, with the title and the day of an event that the
/// person had begun.
Future<void> openNewBirthday(BuildContext context, CalendarData data, EventDraft begun) {
  final draft = newBirthday(
    calendarId: begun.calendarId,
    timeZone: begun.timeZone,
    day: begun.start,
    today: data.today,
    title: begun.title,
  );
  return openBirthdayEditor(context, data, draft);
}

class BirthdayEditor extends StatefulWidget {
  const BirthdayEditor({
    super.key,
    required this.data,
    required this.draft,
    this.birthday,
    this.instance,
  });

  final CalendarData data;

  /// What the page starts with, and what it changes.
  final EventDraft draft;
  final Event? birthday;
  final Instance? instance;

  @override
  State<BirthdayEditor> createState() => _BirthdayEditorState();
}

class _BirthdayEditorState extends State<BirthdayEditor> {
  late final _title = TextEditingController(text: _draft.title);

  /// What would be saved if the person changed nothing.
  late final Event _untouched = widget.birthday ?? _draft.toEvent('');

  /// One id for every try, so a second try can't make a second birthday.
  late final String _newId = newEventId();

  /// Where it starts as long as nobody knows the year of birth.
  late final int _firstYear = _draft.start.year;

  bool _isSaving = false;

  EventDraft get _draft => widget.draft;
  bool get _isNew => widget.birthday == null;

  @override
  void initState() {
    super.initState();
    // They remember how the draft was, so they can't wait until something changed.
    _untouched;
    _firstYear;
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_isSaving) return;
    _draft.title = _title.text.trim();
    if (_draft.title.isEmpty) {
      showMessage(context, 'Say whose birthday it is.');
      return;
    }
    setState(() => _isSaving = true);
    final saved = await callHome(context, _send);
    if (!mounted) return;
    if (saved == null) {
      setState(() => _isSaving = false);
      return;
    }
    showSaved(context, saved);
    Navigator.of(context).pop();
  }

  Future<Saved> _send() async {
    final birthday = widget.birthday;
    if (birthday == null) return widget.data.createEvent(_draft.toEvent(_newId));
    final changes = _draft.changesFrom(birthday);
    if (changes.isEmpty) return Saved.atHome;
    return widget.data.changeBirthday(birthday, changes, instance: widget.instance!);
  }

  /// Closes the page, after a question when something would be lost.
  Future<void> _close() async {
    _draft.title = _title.text.trim();
    if (_draft.changesFrom(_untouched).isNotEmpty) {
      final discards = await askYesOrNo(
        context,
        question: _isNew ? 'Discard this birthday?' : 'Discard your changes?',
        yes: 'Discard',
        no: 'Keep editing',
      );
      if (!discards) return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _pickDay() async {
    // This year's, because the year of birth has a row of its own.
    final shownDay = dayInYear(_draft.start, widget.data.today.year);
    final day = await pickDay(context, shownDay, widget.data);
    if (day == null || !mounted) return;
    _setBirthDate(day, _draft.birthYear);
  }

  Future<void> _pickYear() async {
    final text = await askText(
      context,
      title: 'Year of birth',
      text: '${_draft.birthYear ?? ''}',
      action: 'Set',
    );
    if (text == null || !mounted) return;
    final year = int.tryParse(text.trim());
    final thisYear = widget.data.today.year;
    if (year == null || year < _firstBirthYear || year > thisYear) {
      showMessage(context, 'Type a year from $_firstBirthYear to $thisYear.');
      return;
    }
    _setBirthDate(_draft.start, year);
  }

  void _setBirthDate(DateTime day, int? year) {
    if (year != null && !existsInYear(day, year)) {
      showMessage(context, 'There was no 29 February in $year.');
      return;
    }
    setState(() => setBirthDate(_draft, day, year: year, firstYear: _firstYear));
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
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Close without saving',
            icon: const Icon(Icons.close),
            onPressed: _close,
          ),
          title: Text(_isNew ? 'New birthday' : 'Edit birthday'),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: AccentButton(label: 'Save', onPressed: _isSaving ? null : _save),
            ),
          ],
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: EditorCard(rows: _buildRows()),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  List<Widget> _buildRows() {
    final birthYear = _draft.birthYear;
    final calendar = widget.data.findCalendar(_draft.calendarId);
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
        child: TextField(
          controller: _title,
          autofocus: _isNew,
          textCapitalization: TextCapitalization.sentences,
          onSubmitted: (_) => _save(),
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
          decoration: const InputDecoration(
            labelText: 'Title',
            floatingLabelBehavior: FloatingLabelBehavior.always,
            hintText: "Like Sam's birthday",
            border: InputBorder.none,
          ),
        ),
      ),
      EditorRow(
        icon: Icons.cake_outlined,
        label: 'Day',
        onTap: _pickDay,
        child: Text('${_draft.start.day} ${monthName(_draft.start)}, every year'),
      ),
      EditorRow(
        label: 'Year of birth',
        onTap: _pickYear,
        trailing: birthYear == null
            ? null
            : IconButton(
                tooltip: 'Remove the year',
                icon: const Icon(Icons.close, size: 18),
                onPressed: () => _setBirthDate(_draft.start, null),
              ),
        child: Text(birthYear == null ? 'Add the year of birth' : 'Born in $birthYear'),
      ),
      EditorChoice<String>(
        mark: ColourMark(colour: calendar?.colour ?? 'grey'),
        label: 'Calendar',
        value: _draft.calendarId,
        choices: {for (final it in widget.data.changeableCalendars) it.id: it.name},
        onChanged: (calendarId) => setState(() => _draft.calendarId = calendarId),
      ),
      ReminderRows(
        reminders: _draft.reminders ?? calendar?.allDayReminders ?? const [],
        allDay: true,
        timeWords: TimeWords.of(widget.data.settings.timeFormat),
        onChanged: (reminders) => setState(() => _draft.reminders = reminders),
      ),
    ];
  }
}
