// The deleted events of the last 30 days, to bring back or to remove for good.
import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import 'dates.dart';
import 'editor_rows.dart';
import 'invitations.dart';
import 'pickers.dart';
import 'widgets.dart';

Future<void> openTrash(BuildContext context, CalendarData data) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TrashScreen(data: data)));

class TrashScreen extends StatefulWidget {
  const TrashScreen({super.key, required this.data});

  final CalendarData data;

  @override
  State<TrashScreen> createState() => _TrashScreenState();
}

class _TrashScreenState extends State<TrashScreen> {
  /// Null until home has answered.
  List<TrashEntry>? _entries;

  bool _canReachHome = true;

  @override
  void initState() {
    super.initState();
    // callHome can show a message, which needs the screen to be there.
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final entries = await callHome(context, widget.data.listTrash);
    if (!mounted) return;
    setState(() {
      _entries = entries ?? _entries;
      _canReachHome = entries != null;
    });
  }

  Future<void> _restore(TrashEntry entry) async {
    final isDone = await callHome(context, () async {
      await widget.data.restoreFromTrash(entry);
      return true;
    });
    if (!mounted) return;
    if (isDone != null) showMessage(context, '${entry.entry.title} is back in your calendar');
    await offerToTellGuests(context, widget.data);
    if (mounted) await _load();
  }

  Future<void> _removeForGood(TrashEntry entry) async {
    final isSure = await askYesOrNo(
      context,
      question: 'Delete ${entry.entry.title} forever? This can not be undone.',
      yes: 'Delete forever',
      no: 'Keep it',
    );
    if (!isSure || !mounted) return;
    await callHome(context, () => widget.data.removeFromTrash(entry));
    if (mounted) await _load();
  }

  Future<void> _empty() async {
    final isSure = await askYesOrNo(
      context,
      question:
          'Delete everything in the trash forever? That includes what others deleted from '
          'calendars that you share. This can not be undone.',
      yes: 'Empty trash',
      no: 'Keep it',
    );
    if (!isSure || !mounted) return;
    await callHome(context, widget.data.emptyTrash);
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final hasEntries = _entries?.isNotEmpty ?? false;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Trash'),
        actions: [if (hasEntries) TextButton(onPressed: _empty, child: const Text('Empty trash'))],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: _buildBody(),
          ),
        ),
      ),
    );
  }

  Widget _buildBody() {
    final entries = _entries;
    if (entries == null) {
      if (_canReachHome) return const Center(child: CircularProgressIndicator());
      return Center(
        child: OutlinedButton(onPressed: _load, child: const Text('Try again')),
      );
    }
    final timeWords = TimeWords.of(widget.data.settings.timeFormat);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SmallText(
          entries.isEmpty
              ? 'Nothing here. Deleted events stay in the trash for 30 days.'
              : 'Deleted events stay here for 30 days. Then they are gone for good.',
        ),
        const SizedBox(height: 12),
        if (entries.isNotEmpty)
          EditorCard(
            rows: [
              for (final entry in entries)
                _TrashRow(
                  entry: entry,
                  timeWords: timeWords,
                  onRestore: () => _restore(entry),
                  onRemove: () => _removeForGood(entry),
                ),
            ],
          ),
      ],
    );
  }
}

class _TrashRow extends StatelessWidget {
  const _TrashRow({
    required this.entry,
    required this.timeWords,
    required this.onRestore,
    required this.onRemove,
  });

  final TrashEntry entry;
  final TimeWords timeWords;
  final VoidCallback onRestore, onRemove;

  @override
  Widget build(BuildContext context) {
    final title = entry.entry.title;
    return EditorRow(
      mark: ColourMark(colour: entry.entry.colour),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Restore $title',
            icon: const Icon(Icons.restore),
            onPressed: onRestore,
          ),
          IconButton(
            tooltip: 'Delete $title forever',
            icon: const Icon(Icons.delete_forever_outlined),
            onPressed: onRemove,
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title),
            SmallText(_whenItHappens()),
            SmallText('Deleted ${timeWords.shortDayAndTime(entry.deletedAt)}'),
          ],
        ),
      ),
    );
  }

  String _whenItHappens() {
    final when = timeWords.entryDayAndTime(entry.entry);
    return entry.deleted.isWholeSeries ? 'Repeats from $when' : when;
  }
}
