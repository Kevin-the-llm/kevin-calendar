// Where a subscribed calendar comes from, and whether that works.
import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import '../data/models.dart';
import 'dates.dart';
import 'editor_rows.dart';
import 'look.dart';
import 'setting_rows.dart';
import 'widgets.dart';

const _refreshChoices = {
  1: 'Every hour',
  3: 'Every 3 hours',
  6: 'Every 6 hours',
  12: 'Every 12 hours',
  24: 'Every day',
  168: 'Every week',
};

class SubscriptionCard extends StatelessWidget {
  const SubscriptionCard({
    super.key,
    required this.data,
    required this.calendar,
    required this.subscription,
  });

  final CalendarData data;
  final Calendar calendar;
  final Subscription subscription;

  @override
  Widget build(BuildContext context) {
    final problem = subscription.problem;
    return EditorCard(
      rows: [
        EditorRow(
          icon: Icons.link,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(subscription.source),
                Text(
                  _refreshedWords(),
                  style: TextStyle(fontSize: 13, color: context.palette.soft),
                ),
              ],
            ),
          ),
        ),
        if (problem != null)
          EditorRow(
            mark: Icon(Icons.warning_amber, size: 20, color: context.palette.dangerInk),
            child: Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text(problem)),
          ),
        if (calendar.role.canManage)
          SettingChoice<int>(
            name: 'Read it',
            value: subscription.refreshHours,
            choices: {
              ..._refreshChoices,
              if (!_refreshChoices.containsKey(subscription.refreshHours))
                subscription.refreshHours: 'Every ${subscription.refreshHours} hours',
            },
            onChanged: (hours) =>
                callHome(context, () => data.changeCalendar(calendar, {'refresh_hours': hours})),
          ),
        _RefreshRow(data: data, calendar: calendar),
      ],
    );
  }

  String _refreshedWords() {
    final refreshedAt = subscription.refreshedAt;
    if (refreshedAt == null) return 'Not all events are here yet';
    final timeWords = TimeWords.of(data.settings.timeFormat);
    return 'Last read ${timeWords.shortDayAndTime(data.clockTimeAt(refreshedAt))}';
  }
}

/// Reads the calendar's address when it is tapped.
class _RefreshRow extends StatefulWidget {
  const _RefreshRow({required this.data, required this.calendar});

  final CalendarData data;
  final Calendar calendar;

  @override
  State<_RefreshRow> createState() => _RefreshRowState();
}

class _RefreshRowState extends State<_RefreshRow> {
  bool _isReading = false;

  Future<void> _refresh() async {
    setState(() => _isReading = true);
    await refreshCalendar(context, widget.data, widget.calendar);
    if (mounted) setState(() => _isReading = false);
  }

  @override
  Widget build(BuildContext context) => EditorRow(
    icon: Icons.refresh,
    onTap: _isReading ? null : _refresh,
    child: Text(_isReading ? 'Reading…' : 'Read it now'),
  );
}

/// Reads a subscription now, and says how it went.
Future<void> refreshCalendar(BuildContext context, CalendarData data, Calendar calendar) async {
  final refreshed = await callHome(context, () => data.refreshSubscription(calendar));
  if (refreshed == null || !context.mounted) return;
  showMessage(context, refreshed.subscription?.problem ?? '${calendar.name} is up to date');
}

/// Says why a subscription doesn't work, with a way to try again.
Future<void> showSubscriptionProblem(
  BuildContext context,
  CalendarData data,
  Calendar calendar,
) async {
  final triesAgain = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: context.palette.bg,
      title: Text("${calendar.name} can't be read"),
      content: Text('${calendar.subscription?.problem ?? ''} The events of the last time stay.'),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close')),
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Try again'),
        ),
      ],
    ),
  );
  if (triesAgain != true || !context.mounted) return;
  await refreshCalendar(context, data, calendar);
}
