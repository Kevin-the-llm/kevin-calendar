// Bringing in a file of another calendar app: a dialog on a computer, and a
// full screen on a phone.
import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import '../data/calendar_file.dart';
import '../data/calendar_import.dart';
import '../platform/file_picker.dart';
import 'add_calendar.dart';
import 'calendar_screen.dart' show wideLayoutWidth;
import 'dates.dart';
import 'editor_rows.dart';
import 'look.dart';
import 'widgets.dart';

const fileNotReadableWords = "This file can't be read, or it is larger than 10 MB.";

/// Opens the import. [file] is one that another app shared.
Future<void> openImport(BuildContext context, CalendarData data, {CalendarFile? file}) =>
    openImportView(context, ImportView(data: data, sharedFile: file));

/// Opens a view of an import, as a full screen or a dialog.
Future<void> openImportView(BuildContext context, Widget view) {
  if (MediaQuery.sizeOf(context).width < wideLayoutWidth) {
    return Navigator.of(context)
        .push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => view));
  }
  return showDialog<void>(
    context: context,
    builder: (_) => Dialog(
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 680),
        child: view,
      ),
    ),
  );
}

/// First the choice of a file, then where its calendars go, then the report.
class ImportView extends StatefulWidget {
  const ImportView({super.key, required this.data, this.sharedFile});

  final CalendarData data;
  final CalendarFile? sharedFile;

  @override
  State<ImportView> createState() => _ImportViewState();
}

class _ImportViewState extends State<ImportView> {
  /// Null until there is a file that can be read.
  CalendarImport? _import;

  /// True while home reads the file or takes its events in.
  bool _isBusy = false;

  @override
  void initState() {
    super.initState();
    final sharedFile = widget.sharedFile;
    if (sharedFile != null) _open(sharedFile);
  }

  @override
  void dispose() {
    _import?.dispose();
    super.dispose();
  }

  Future<void> _choose() async {
    final CalendarFile? file;
    try {
      file = await filePicker.choose();
    } on FileNotReadable {
      if (mounted) showMessage(context, fileNotReadableWords);
      return;
    }
    if (file != null && mounted) await _open(file);
  }

  Future<void> _open(CalendarFile file) async {
    final import = CalendarImport(widget.data, file, pickColour: pickUnusedColour);
    setState(() => _isBusy = true);
    // Not before the first frame, because it can show a message.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return import.dispose();
    final isRead = await callHome(context, () async {
      await import.lookInside();
      return true;
    });
    if (!mounted || isRead == null) {
      import.dispose();
      if (mounted) setState(() => _isBusy = false);
      return;
    }
    setState(() {
      _import = import;
      _isBusy = false;
    });
  }

  Future<void> _run(CalendarImport import) async {
    setState(() => _isBusy = true);
    await callHome(context, import.run);
    if (mounted) setState(() => _isBusy = false);
  }

  @override
  Widget build(BuildContext context) =>
      ImportFrame(title: 'Import', listenable: Listenable.merge([_import]), buildStep: _buildStep);

  List<Widget> _buildStep(BuildContext context) {
    final import = _import;
    if (import == null) return _isBusy ? [const ImportProgress('Reading the file')] : _buildStart();
    final report = import.report;
    if (_isBusy) {
      final share = report == null || report.total == 0 ? null : report.done / report.total;
      return [ImportProgress('Bringing in ${eventWords(import.chosenCount)}', share: share)];
    }
    if (report != null && report.isFinished) return buildImportReport(context, report);
    return _buildTargets(import);
  }

  List<Widget> _buildStart() => [
    const Text(
      'Bring in your events from another calendar app, with their repeats and reminders. '
      'Nobody gets an email about it.',
      style: TextStyle(fontSize: 15),
    ),
    const SizedBox(height: 16),
    Text(
      'From Google Calendar: on a computer, open its settings, then Import & export, then '
      'Export. That gives a ZIP file with all your calendars. Choose it here.',
      style: TextStyle(fontSize: 15, color: context.palette.soft),
    ),
    const SizedBox(height: 24),
    Align(
      alignment: Alignment.centerLeft,
      child: AccentButton(label: 'Choose a file', onPressed: _choose),
    ),
  ];

  List<Widget> _buildTargets(CalendarImport import) => [
    const Text('Choose where each calendar goes.', style: TextStyle(fontSize: 15)),
    const SizedBox(height: 16),
    EditorCard(
      rows: [
        for (final (index, calendar) in import.found.indexed)
          _TargetRow(
            calendar: calendar,
            target: import.targets[index],
            choices: {
              const NewCalendarTarget(): 'New calendar',
              for (final own in import.ownCalendars) OldCalendarTarget(own.id): own.name,
              const NoTarget(): "Don't import",
            },
            onChanged: (target) => import.choose(index, target),
          ),
      ],
    ),
    const SizedBox(height: 24),
    Align(
      alignment: Alignment.centerLeft,
      child: AccentButton(
        label: 'Import ${eventWords(import.chosenCount)}',
        onPressed: import.chosenCount == 0 ? null : () => _run(import),
      ),
    ),
  ];
}

/// The bar and the scrolling page of an import.
class ImportFrame extends StatelessWidget {
  const ImportFrame({
    super.key,
    required this.title,
    required this.listenable,
    required this.buildStep,
  });

  final String title;

  /// Tells when [buildStep] has something else to show.
  final Listenable listenable;
  final List<Widget> Function(BuildContext context) buildStep;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(title),
      leading: IconButton(
        tooltip: 'Close',
        icon: const Icon(Icons.close),
        onPressed: () => Navigator.of(context).pop(),
      ),
    ),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: listenable,
        builder: (context, _) =>
            ListView(padding: const EdgeInsets.all(16), children: buildStep(context)),
      ),
    ),
  );
}

/// Says what goes on. [share] is how much is done, from 0 to 1.
class ImportProgress extends StatelessWidget {
  const ImportProgress(this.words, {super.key, this.share});

  final String words;
  final double? share;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 16,
    children: [
      Text(words, style: const TextStyle(fontSize: 15)),
      LinearProgressIndicator(value: share, semanticsLabel: words),
    ],
  );
}

/// What came in, with a button to close the view.
List<Widget> buildImportReport(BuildContext context, ImportReport report) => [
  Semantics(
    header: true,
    child: const Text(
      'Your events are in',
      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
    ),
  ),
  const SizedBox(height: 8),
  Text(reportWords(report), style: const TextStyle(fontSize: 15)),
  if (report.notes.isNotEmpty) ...[
    const SizedBox(height: 24),
    EditorCard(rows: [for (final note in report.notes) _NoteRow(note: note)]),
  ],
  const SizedBox(height: 24),
  Align(
    alignment: Alignment.centerLeft,
    child: AccentButton(label: 'Done', onPressed: () => Navigator.of(context).pop()),
  ),
];

/// "1 event" or "214 events".
String eventWords(int count) => count == 1 ? '1 event' : '$count events';

/// Like "240 added, 2 updated, 1 was already there, 3 skipped."
String reportWords(ImportReport report) {
  final parts = [
    if (report.added > 0) '${report.added} added',
    if (report.updated > 0) '${report.updated} updated',
    if (report.unchanged > 0)
      '${report.unchanged} ${report.unchanged == 1 ? 'was' : 'were'} already there',
    if (report.skipped > 0) '${report.skipped} skipped',
  ];
  return parts.isEmpty ? 'There were no events.' : '${parts.join(', ')}.';
}

/// One calendar of the file, with a menu for where it goes.
class _TargetRow extends StatelessWidget {
  const _TargetRow({
    required this.calendar,
    required this.target,
    required this.choices,
    required this.onChanged,
  });

  final FoundCalendar calendar;
  final ImportTarget target;
  final Map<ImportTarget, String> choices;
  final ValueChanged<ImportTarget> onChanged;

  @override
  Widget build(BuildContext context) => MenuAnchor(
    menuChildren: [
      for (final MapEntry(key: choice, value: words) in choices.entries)
        MenuItemButton(
          onPressed: () => onChanged(choice),
          trailingIcon: choice == target ? const Icon(Icons.check, size: 18) : null,
          child: Text(words),
        ),
    ],
    builder: (context, menu, _) => EditorRow(
      hasMarkSpace: false,
      onTap: () => menu.isOpen ? menu.close() : menu.open(),
      trailing: const EditorIcon(Icons.keyboard_arrow_down),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          spacing: 12,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(calendar.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text(
                    eventWords(calendar.eventCount),
                    style: TextStyle(fontSize: 13, color: context.palette.soft),
                  ),
                ],
              ),
            ),
            Expanded(child: Text(choices[target] ?? '', textAlign: TextAlign.end)),
          ],
        ),
      ),
    ),
  );
}

/// What happened to one event.
class _NoteRow extends StatelessWidget {
  const _NoteRow({required this.note});

  final ImportNote note;

  @override
  Widget build(BuildContext context) {
    final day = note.day;
    final title = note.title.isEmpty ? '(No title)' : note.title;
    return EditorRow(
      icon: note.skipped ? Icons.block : Icons.info_outline,
      label: note.skipped ? 'Skipped' : 'Changed',
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              day == null ? title : '$title, ${day.day} ${monthAndYear(day)}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            Text(note.text, style: TextStyle(fontSize: 13, color: context.palette.soft)),
          ],
        ),
      ),
    );
  }
}
