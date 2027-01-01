// The page where a person fills in a new task for Kevin Tasks.
import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import '../data/days.dart';
import '../data/event_draft.dart';
import 'dates.dart';
import 'editor_page.dart';
import 'editor_rows.dart';
import 'event_editor.dart';
import 'new_kind.dart';
import 'pickers.dart';
import 'widgets.dart';

/// Opens the page for a new task on the day of [start], and at its time unless
/// [allDay].
Future<void> openTaskEditor(
  BuildContext context,
  CalendarData data, {
  String title = '',
  required DateTime start,
  required bool allDay,
}) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => TaskEditor(data: data, title: title, start: start, allDay: allDay),
    ),
  );
}

class TaskEditor extends StatefulWidget {
  const TaskEditor({
    super.key,
    required this.data,
    required this.title,
    required this.start,
    required this.allDay,
  });

  final CalendarData data;

  /// What the page starts with.
  final String title;
  final DateTime start;
  final bool allDay;

  @override
  State<TaskEditor> createState() => _TaskEditorState();
}

class _TaskEditorState extends State<TaskEditor> {
  late final _title = TextEditingController(text: widget.title);
  final _notes = TextEditingController();
  late DateTime _start = widget.start;
  late bool _allDay = widget.allDay;

  /// One key for every try, so a second try can't make a second task.
  final _key = newEventId();

  bool _isSaving = false;

  @override
  void dispose() {
    _title.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_isSaving) return;
    final title = _title.text.trim();
    if (title.isEmpty) {
      showMessage(context, 'Give the task a title first.');
      return;
    }
    setState(() => _isSaving = true);
    final time = _allDay ? null : writeClockTime(_start).split('T').last;
    final isSaved = await callHome(context, () async {
      await widget.data.addTask(
        title,
        dayOf(_start),
        time: time,
        notes: _notes.text.trim(),
        key: _key,
      );
      return true;
    });
    if (!mounted) return;
    if (isSaved == null) {
      setState(() => _isSaving = false);
      return;
    }
    showMessage(context, 'Task saved');
    Navigator.of(context).pop();
  }

  /// Closes the page, after a question when something would be lost.
  Future<void> _close() async {
    final hasWords = _title.text.trim().isNotEmpty || _notes.text.trim().isNotEmpty;
    if (hasWords) {
      final discards = await askYesOrNo(
        context,
        question: 'Discard this task?',
        yes: 'Discard',
        no: 'Keep editing',
      );
      if (!discards) return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  void _pickKind(NewKind kind) =>
      openOtherKind(context, widget.data, kind, title: _title.text, start: _start, allDay: _allDay);

  Future<void> _pickDay() async {
    final day = await pickDay(context, _start, widget.data);
    if (day == null) return;
    setState(() => _start = day.add(_start.difference(dayOf(_start))));
  }

  Future<void> _pickTime() async {
    final time = await pickTime(context, _start, widget.data);
    if (time != null) setState(() => _start = dayOf(_start).add(time));
  }

  /// Turns "All day" on or off. A day alone has no time to go back to.
  void _setAllDay(bool allDay) => setState(() {
    final hasTime = _start != dayOf(_start);
    _allDay = allDay;
    if (!allDay && !hasTime) _start = nextHalfHour(widget.data, _start);
  });

  @override
  Widget build(BuildContext context) => EditorPage(
    title: 'New task',
    onSave: _isSaving ? null : _save,
    onClose: _close,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NewKindPicker(data: widget.data, kind: NewKind.task, onPicked: _pickKind),
        EditorCard(rows: _buildRows()),
        const SizedBox(height: 12),
        const SmallText('It goes into your list in Kevin Tasks.'),
      ],
    ),
  );

  List<Widget> _buildRows() {
    final timeWords = TimeWords.of(widget.data.settings.timeFormat);
    return [
      TitleField(controller: _title, startsHere: true, onSubmitted: _save),
      EditorRow(
        icon: Icons.schedule,
        label: 'Day',
        onTap: _pickDay,
        child: Text(fullDay(_start), style: const TextStyle(fontWeight: FontWeight.w600)),
      ),
      if (!_allDay) EditorRow(label: 'Time', onTap: _pickTime, child: Text(timeWords.time(_start))),
      EditorSwitch(label: 'All day', value: _allDay, onChanged: _setAllDay),
      EditorText(icon: Icons.notes, hint: 'Add a description', controller: _notes, isLong: true),
    ];
  }
}
