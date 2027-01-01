import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import '../data/days.dart';
import '../data/event_draft.dart';
import 'dates.dart';
import 'editor_rows.dart';
import 'event_editor.dart';
import 'kevin_help.dart';
import 'look.dart';
import 'new_kind.dart';
import 'popover.dart';
import 'widgets.dart';

/// Asks only for a title, for an event at the time that was tapped: next to
/// [place] on a wide screen, or at the bottom of a phone.
Future<void> openQuickCreate(
  BuildContext context,
  CalendarData data,
  EventDraft draft,
  Rect place, {
  required bool isWide,
}) {
  if (isWide) {
    return showPopover(context, place, (_) => QuickCreate(data: data, draft: draft));
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.palette.card,
    builder: (context) => Padding(
      // Stays above the keyboard.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: QuickCreate(data: data, draft: draft),
      ),
    ),
  );
}

class QuickCreate extends StatefulWidget {
  const QuickCreate({super.key, required this.data, required this.draft});

  final CalendarData data;
  final EventDraft draft;

  @override
  State<QuickCreate> createState() => _QuickCreateState();
}

class _QuickCreateState extends State<QuickCreate> {
  final _title = TextEditingController();

  /// One id for every try, so a second try can't make a second event.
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

  /// Lets Kevin read the words, and opens the editor with what he read.
  Future<void> _fillIn() async {
    final sentence = _title.text.trim();
    setState(() => _isReading = true);
    final read = await askToFillIn(context, widget.data, sentence);
    if (!mounted) return;
    setState(() => _isReading = false);
    if (read == null) return;
    _draft.takeFrom(read);
    _showEditor(help: KevinHelp(sentence, read));
  }

  /// Opens the page for something else than an event, with what was typed.
  void _pickKind(NewKind kind) => openOtherKind(
    context,
    widget.data,
    kind,
    title: _title.text,
    start: _draft.start,
    allDay: _draft.allDay,
  );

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
    final calendars = widget.data.changeableCalendars;
    final isBusy = _isSaving || _isReading;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: NewKindPicker(data: widget.data, kind: NewKind.event, onPicked: _pickKind),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: TextField(
            controller: _title,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            onSubmitted: (_) => _save(),
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            decoration: const InputDecoration(hintText: 'Add a title'),
          ),
        ),
        if (widget.data.settings.kevin) FillInRow(isReading: _isReading, onTap: _fillIn),
        EditorRow(icon: Icons.schedule, child: Text(_when())),
        EditorChoice<String>(
          mark: ColourMark(colour: _colour()),
          label: 'Calendar',
          value: _draft.calendarId,
          choices: {for (final calendar in calendars) calendar.id: calendar.name},
          onChanged: (calendarId) => setState(() => _draft.calendarId = calendarId),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            spacing: 8,
            children: [
              TextButton(onPressed: isBusy ? null : _openEditor, child: const Text('More options')),
              AccentButton(label: 'Save', onPressed: isBusy ? null : _save),
            ],
          ),
        ),
      ],
    );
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
