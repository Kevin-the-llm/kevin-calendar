// The guests of an event and their answers, in its details.
import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import '../data/models.dart';
import 'invitations.dart';
import 'look.dart';
import 'pickers.dart';
import 'widgets.dart';

const _answerWords = {
  Answer.needsAction: 'no answer yet',
  Answer.accepted: 'yes',
  Answer.tentative: 'maybe',
  Answer.declined: 'no',
};

/// Like "3 guests: 1 yes, 2 no answer yet".
String guestSummary(List<Guest> guests) {
  final counts = <String>[];
  for (final answer in [Answer.accepted, Answer.tentative, Answer.declined, Answer.needsAction]) {
    final count = guests.where((guest) => guest.answer == answer).length;
    if (count > 0) counts.add('$count ${_answerWords[answer]}');
  }
  return '${guestCountWords(guests.length)}: ${counts.join(', ')}';
}

class GuestList extends StatelessWidget {
  const GuestList({super.key, required this.event, required this.onTell});

  final Event event;

  /// Tells the guests how the event is now.
  final VoidCallback onTell;

  @override
  Widget build(BuildContext context) {
    final organizer = event.organizer;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(guestSummary(event.guests)),
        const SizedBox(height: 6),
        if (organizer != null)
          _PersonRow(
            icon: Icons.star_outline,
            words: organizer.isMe ? 'You' : organizer.shownName,
            details: const ['Organizer'],
          ),
        for (final guest in event.guests) _buildGuest(guest),
        if (event.guestsToTell > 0) ...[
          const SizedBox(height: 4),
          SmallText('${guestCountWords(event.guestsToTell)} not told yet'),
          OutlinedButton(onPressed: onTell, child: const Text('Send now')),
        ],
      ],
    );
  }

  Widget _buildGuest(Guest guest) => _PersonRow(
    icon: switch (guest.answer) {
      Answer.accepted => Icons.check_circle_outline,
      Answer.tentative => Icons.help_outline,
      Answer.declined => Icons.cancel_outlined,
      Answer.needsAction => Icons.radio_button_unchecked,
    },
    words: guest.shownName,
    spokenAnswer: _answerWords[guest.answer],
    details: [if (guest.isOptional) 'Optional', if (guest.note.isNotEmpty) guest.note],
  );
}

class _PersonRow extends StatelessWidget {
  const _PersonRow({
    required this.icon,
    required this.words,
    required this.details,
    this.spokenAnswer,
  });

  final IconData icon;
  final String words;

  /// The icon, for a screen reader.
  final String? spokenAnswer;
  final List<String> details;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Icon(icon, size: 20, color: context.palette.soft, semanticLabel: spokenAnswer),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [Text(words), for (final detail in details) SmallText(detail)],
            ),
          ),
        ],
      ),
    ),
  );
}

/// Asks whether the person comes.
class InvitationQuestion extends StatefulWidget {
  const InvitationQuestion({
    super.key,
    required this.data,
    required this.event,
    required this.onAnswered,
  });

  final CalendarData data;
  final Event event;
  final VoidCallback onAnswered;

  @override
  State<InvitationQuestion> createState() => _InvitationQuestionState();
}

class _InvitationQuestionState extends State<InvitationQuestion> {
  bool _isSending = false;

  Future<void> _send(Answer answer, {String? note}) async {
    setState(() => _isSending = true);
    final invitationId = widget.event.invitationId;
    final isSaved = await answerInvitation(context, widget.data, invitationId, answer, note: note);
    if (!mounted) return;
    setState(() => _isSending = false);
    if (isSaved) widget.onAnswered();
  }

  Future<void> _addNote(Answer answer) async {
    final note = await askText(
      context,
      title: 'Note to the organizer',
      text: '',
      action: 'Send',
      isLong: true,
    );
    if (note != null && note.isNotEmpty && mounted) await _send(answer, note: note);
  }

  @override
  Widget build(BuildContext context) {
    final answer = widget.event.myAnswer!;
    final isAnswered = answer != Answer.needsAction;
    final repeats = widget.event.rrule != null || widget.event.seriesId != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        Text(repeats ? 'Are you coming? This is for all of them.' : 'Are you coming?'),
        AnswerButtons(answer: answer, onAnswer: _isSending ? null : _send),
        if (isAnswered && widget.event.isReplyDue)
          const SmallText("The organizer doesn't know your answer yet. Tap it to send it again."),
        if (isAnswered)
          TextButton(
            onPressed: _isSending ? null : () => _addNote(answer),
            child: const Text('Add a note'),
          ),
      ],
    );
  }
}
