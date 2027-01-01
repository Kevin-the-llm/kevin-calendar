// The invitations that wait for an answer, behind a button in the top bar.
import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import '../data/models.dart';
import 'dates.dart';
import 'event_block.dart';
import 'invitations.dart';
import 'look.dart';
import 'popover.dart';
import 'widgets.dart';

/// A button with the number of open invitations. Nothing when there are none.
class InvitationsButton extends StatelessWidget {
  const InvitationsButton({super.key, required this.data, required this.isWide});

  final CalendarData data;
  final bool isWide;

  @override
  Widget build(BuildContext context) {
    final count = data.openInvitations.length;
    if (count == 0) return const SizedBox.shrink();
    return IconButton(
      tooltip: count == 1 ? '1 invitation' : '$count invitations',
      icon: Badge.count(count: count, child: const Icon(Icons.mail_outline)),
      onPressed: () => _open(context),
    );
  }

  void _open(BuildContext context) {
    final panel = InvitationsPanel(data: data);
    if (isWide) {
      showPopover<void>(context, placeOf(context), (_) => SingleChildScrollView(child: panel));
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          body: SafeArea(child: SingleChildScrollView(child: panel)),
        ),
      ),
    );
  }
}

class InvitationsPanel extends StatelessWidget {
  const InvitationsPanel({super.key, required this.data});

  final CalendarData data;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) {
      final invitations = data.openInvitations;
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 8, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Invitations',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            if (invitations.isEmpty) const Text('You answered them all.'),
            for (final entry in invitations)
              _Invitation(key: ValueKey(entry.instance.eventId), data: data, entry: entry),
          ],
        ),
      );
    },
  );
}

class _Invitation extends StatefulWidget {
  const _Invitation({super.key, required this.data, required this.entry});

  final CalendarData data;
  final CalendarEntry entry;

  @override
  State<_Invitation> createState() => _InvitationState();
}

class _InvitationState extends State<_Invitation> {
  bool _isSending = false;

  Future<void> _send(Answer answer) async {
    setState(() => _isSending = true);
    final instance = widget.entry.instance;
    final invitationId = instance.seriesId ?? instance.eventId;
    await answerInvitation(context, widget.data, invitationId, answer);
    if (mounted) setState(() => _isSending = false);
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final timeWords = TimeWords.of(widget.data.settings.timeFormat);
    final repeats = entry.instance.seriesId != null;
    return Container(
      margin: const EdgeInsets.only(top: 12, right: 12),
      padding: const EdgeInsets.only(top: 12),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: context.palette.edge)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(entry.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          SmallText(timeWords.entryDayAndTime(entry)),
          if (repeats) const SmallText('Repeats. Your answer is for all of them.'),
          if (entry.instance.location.isNotEmpty) SmallText(entry.instance.location),
          const SizedBox(height: 8),
          AnswerButtons(answer: entry.instance.myAnswer, onAnswer: _isSending ? null : _send),
        ],
      ),
    );
  }
}
