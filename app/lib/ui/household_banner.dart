// What the household asks of this person, above the days of the calendar.
import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import '../data/models.dart';
import 'add_calendar.dart';
import 'banner_question.dart';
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
      return BannerQuestion(
        words: '${request.person.name} asks to see one of your calendars.',
        yes: 'Share',
        onYes: () => _answer(context, request),
        onNo: () => callHome(context, () => data.declineShareRequest(request)),
      );
    }
    if (!data.offersFamily) return const SizedBox.shrink();
    return BannerQuestion(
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
