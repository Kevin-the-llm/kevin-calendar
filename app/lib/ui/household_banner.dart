// What the household asks of this person, above the days of the calendar.
import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import '../data/models.dart';
import 'add_calendar.dart';
import 'look.dart';
import 'share_dialog.dart';
import 'widgets.dart';

/// Shows one question at a time, or nothing.
class HouseholdBanner extends StatelessWidget {
  const HouseholdBanner({super.key, required this.data});

  final CalendarData data;

  @override
  Widget build(BuildContext context) {
    final request = data.shareRequests.firstOrNull;
    if (request != null) {
      return _Question(
        words: '${request.person.name} asks to see one of your calendars.',
        yes: 'Share',
        onYes: () => _answer(context, request),
        onNo: () => callHome(context, () => data.declineShareRequest(request)),
      );
    }
    if (!data.offersFamily) return const SizedBox.shrink();
    return _Question(
      words: 'Do you want a Family calendar that everyone at home can change?',
      yes: 'Make it',
      onYes: () =>
          callHome(context, () => data.createFamilyCalendar(pickUnusedColour(data.calendars))),
      onNo: () => callHome(context, data.declineFamilyCalendar),
    );
  }

  Future<void> _answer(BuildContext context, ShareRequest request) async {
    final choice = await askWhatToShare(
      context,
      calendars: data.calendars.where((it) => it.role.canManage).toList(),
      people: [request.person],
    );
    if (choice == null || !context.mounted) return;
    final shares = await callHome(
      context,
      () => data.share(choice.calendar, choice.person, choice.role),
    );
    if (shares == null || !context.mounted) return;
    showMessage(context, '${choice.person.name} has ${choice.calendar.name} now');
  }
}

class _Question extends StatelessWidget {
  const _Question({
    required this.words,
    required this.yes,
    required this.onYes,
    required this.onNo,
  });

  final String words, yes;
  final VoidCallback onYes, onNo;

  @override
  Widget build(BuildContext context) {
    final ink = context.palette.tintInk;
    return Container(
      decoration: BoxDecoration(
        color: context.palette.tint,
        border: Border(bottom: BorderSide(color: context.palette.edge)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      // The buttons go below the words where there is no room beside them.
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        children: [
          Text(
            words,
            style: TextStyle(color: ink, fontWeight: FontWeight.w700),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextButton(onPressed: onNo, child: const Text('No')),
              TextButton(onPressed: onYes, child: Text(yes)),
            ],
          ),
        ],
      ),
    );
  }
}
