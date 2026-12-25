// "Send debug logs": the app's own log goes home, where Kevin looks for what went
// wrong. The person can read every line before it goes.
import 'package:material_ui/material_ui.dart';

import '../data/app_log.dart';
import '../data/calendar_data.dart';
import '../data/debug_report.dart';
import '../platform/device_facts.dart';
import 'kevin_mark.dart';
import 'look.dart';
import 'pickers.dart';
import 'widgets.dart';

Future<void> openDebugLog(BuildContext context, CalendarData data, {required bool isAfterCrash}) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DebugLogScreen(data: data, isAfterCrash: isAfterCrash),
      ),
    );

/// Asks once after a crash whether to send the log.
Future<void> offerCrashReport(BuildContext context, CalendarData data) async {
  final log = AppLog.instance;
  if (!log.hasNewCrash) return;
  final wantsToSend = await askYesOrNo(
    context,
    question:
        'The app stopped because of an error. Send its log home, so Kevin can look at it? '
        'It has no words of your events, and you can read it first.',
    yes: 'Look it over',
    no: 'Not now',
  );
  await log.forgetCrash();
  if (wantsToSend && context.mounted) await openDebugLog(context, data, isAfterCrash: true);
}

class DebugLogScreen extends StatefulWidget {
  const DebugLogScreen({super.key, required this.data, required this.isAfterCrash});

  final CalendarData data;
  final bool isAfterCrash;

  @override
  State<DebugLogScreen> createState() => _DebugLogScreenState();
}

class _DebugLogScreenState extends State<DebugLogScreen> {
  final _note = TextEditingController();

  /// What is sent. Lines that come in later are not in it.
  final _lines = AppLog.instance.lines;
  bool _showsLines = false;
  bool _isSending = false;
  DebugReport? _sent;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => _isSending = true);
    final facts = await readDeviceFacts();
    if (!mounted) return;
    final report = NewDebugReport(
      isAfterCrash: widget.isAfterCrash,
      appVersion: facts.appVersion,
      platform: facts.platform,
      note: _note.text.trim(),
      lines: _lines,
    );
    final sent = await callHome(context, () => widget.data.api.sendDebugReport(report));
    if (!mounted) return;
    setState(() {
      _isSending = false;
      _sent = sent;
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Send debug logs')),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 16,
              children: [
                const Text(
                  "This sends the app's own log to your home server, so Kevin can look for what "
                  'went wrong. It has no titles, places or names in it.',
                ),
                if (_sent case final sent?) _KevinsAnswer(report: sent) else ..._buildForm(),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  List<Widget> _buildForm() {
    final lineCount = _lines.length;
    return [
      TextField(
        controller: _note,
        enabled: !_isSending,
        maxLength: 1000,
        minLines: 1,
        maxLines: 4,
        decoration: const InputDecoration(labelText: 'What happened? (optional)'),
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          onPressed: () => setState(() => _showsLines = !_showsLines),
          child: Text(_showsLines ? 'Hide the log' : 'Show what will be sent ($lineCount lines)'),
        ),
      ),
      if (_showsLines) _Card(child: SelectableText(_lines.join('\n'), style: _logStyle)),
      Align(
        alignment: Alignment.centerLeft,
        child: AccentButton(
          label: _isSending ? 'Kevin is looking…' : 'Send',
          onPressed: _isSending || _lines.isEmpty ? null : _send,
        ),
      ),
    ];
  }

  static const _logStyle = TextStyle(fontFamily: 'monospace', fontSize: 12);
}

/// What Kevin said, or that the log is home without his words.
class _KevinsAnswer extends StatelessWidget {
  const _KevinsAnswer({required this.report});

  final DebugReport report;

  @override
  Widget build(BuildContext context) {
    final analysis = report.analysis;
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Row(
            spacing: 10,
            children: [
              const KevinMark(size: 28),
              Text(
                analysis == null ? 'Sent' : 'Kevin says',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
            ],
          ),
          SelectableText(analysis ?? "The log is home. Kevin can't look at it now."),
          SmallText('It is kept on your home server as ${report.id}.'),
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: context.palette.card,
      border: Border.all(color: context.palette.edge),
      borderRadius: BorderRadius.circular(14),
    ),
    child: child,
  );
}
