// Telling guests about an event, and answering an invitation.
import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import '../data/models.dart';
import 'pickers.dart';
import 'widgets.dart';

/// Like "1 guest" or "3 guests".
String guestCountWords(int count) => count == 1 ? '1 guest' : '$count guests';

/// Asks whether the guests should hear of what the person just changed. Saving
/// alone tells nobody. [context] is of a screen that stays.
Future<void> offerToTellGuests(BuildContext context, CalendarData data) async {
  for (final untold in data.takeUntold()) {
    if (!context.mounted) return;
    final guests = guestCountWords(untold.guestCount);
    final tells = await askYesOrNo(
      context,
      question: untold.isCancelled
          ? 'Tell $guests that this is cancelled?'
          : 'Send this to $guests?',
      yes: 'Send',
      no: "Don't send",
    );
    if (tells && context.mounted) await tellGuests(context, data, untold.eventId);
  }
}

/// Sends what the guests of an event don't know yet.
Future<void> tellGuests(BuildContext context, CalendarData data, String eventId) async {
  final isSent = await callHome(context, () async {
    await data.tellGuests(eventId);
    return true;
  });
  if (isSent != null && context.mounted) showMessage(context, 'Sent');
}

/// Answers an invitation. Returns false when it isn't saved.
Future<bool> answerInvitation(
  BuildContext context,
  CalendarData data,
  String invitationId,
  Answer answer, {
  String? note,
}) async {
  final isSent = await callHome(context, () => data.answer(invitationId, answer, note: note));
  if (isSent == null) return false;
  if (context.mounted) {
    showMessage(
      context,
      isSent ? 'Answer sent' : "Your answer is saved, but the organizer doesn't know it yet.",
    );
  }
  return true;
}

const _answerWords = {Answer.accepted: 'Yes', Answer.tentative: 'Maybe', Answer.declined: 'No'};

/// Yes, Maybe and No, with the one that the person said filled in.
class AnswerButtons extends StatelessWidget {
  const AnswerButtons({super.key, required this.answer, required this.onAnswer});

  final Answer? answer;

  /// Null while an answer is on its way.
  final ValueChanged<Answer>? onAnswer;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final MapEntry(key: choice, value: words) in _answerWords.entries)
        _buildButton(choice, words),
    ],
  );

  Widget _buildButton(Answer choice, String words) {
    final onAnswer = this.onAnswer;
    final onPressed = onAnswer == null ? null : () => onAnswer(choice);
    final isChosen = choice == answer;
    return Semantics(
      selected: isChosen,
      child: isChosen
          ? FilledButton(onPressed: onPressed, child: Text(words))
          : OutlinedButton(onPressed: onPressed, child: Text(words)),
    );
  }
}
