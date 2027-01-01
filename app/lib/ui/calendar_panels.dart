// What is around the days on the calendar screen.
import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import 'calendar_view.dart';
import 'look.dart';
import 'mini_month.dart';

/// What the side panel has above the calendars.
class WidePanelTop extends StatelessWidget {
  const WidePanelTop({
    super.key,
    required this.data,
    required this.day,
    required this.onDay,
    required this.onCreate,
  });

  final CalendarData data;
  final DateTime day;
  final ValueChanged<DateTime> onDay;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) => Column(
    spacing: 16,
    children: [
      _CreateButton(onPressed: onCreate),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: MiniMonth(
          day: day,
          today: data.today,
          weekStart: data.settings.weekStart,
          onDay: onDay,
        ),
      ),
    ],
  );
}

/// The small month under a phone's top bar, to jump to a day.
class PullDownMonth extends StatelessWidget {
  const PullDownMonth({
    super.key,
    required this.data,
    required this.day,
    required this.onDay,
    required this.onYear,
  });

  final CalendarData data;
  final DateTime day;
  final ValueChanged<DateTime> onDay;
  final VoidCallback onYear;

  @override
  Widget build(BuildContext context) => Flexible(
    // Scrolls on a phone that lies on its side.
    child: SingleChildScrollView(
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: context.palette.edge)),
        ),
        child: Column(
          children: [
            MiniMonth(
              day: day,
              today: data.today,
              weekStart: data.settings.weekStart,
              rowHeight: 40,
              onDay: onDay,
            ),
            TextButton(onPressed: onYear, child: const Text('Whole year')),
          ],
        ),
      ),
    ),
  );
}

/// The create button of the side panel.
class _CreateButton extends StatelessWidget {
  const _CreateButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Align(
      alignment: Alignment.centerLeft,
      child: FilledButton.icon(
        onPressed: onPressed,
        icon: const Icon(Icons.add, size: 22),
        label: const Text('Create'),
        style: FilledButton.styleFrom(
          minimumSize: const Size(132, 48),
          textStyle: const TextStyle(
            fontFamily: calendarFont,
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    ),
  );
}

/// The round-cornered create button in the corner of a phone.
class PhoneCreateButton extends StatelessWidget {
  const PhoneCreateButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 60,
    child: FloatingActionButton(
      tooltip: 'Create event',
      onPressed: onPressed,
      backgroundColor: context.palette.accent,
      foregroundColor: context.palette.onAccent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: const Icon(Icons.add, size: 30),
    ),
  );
}

/// What the drawer has above the calendars, because a phone's bar is short.
class DrawerTop extends StatelessWidget {
  const DrawerTop({
    super.key,
    required this.view,
    required this.onView,
    required this.onPrint,
    required this.onSettings,
  });

  final CalendarView view;
  final ValueChanged<CalendarView> onView;
  final VoidCallback onPrint;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final choice in CalendarView.choices(isWide: false))
        ListTile(
          title: Text(choice.label(customDaysOnPhone)),
          selected: choice == view,
          trailing: choice == view ? const Icon(Icons.check) : null,
          onTap: () => onView(choice),
        ),
      ListTile(
        leading: const Icon(Icons.print_outlined),
        title: const Text('Print'),
        onTap: onPrint,
      ),
      ListTile(
        leading: const Icon(Icons.settings_outlined),
        title: const Text('Settings'),
        onTap: onSettings,
      ),
    ],
  );
}

class NotHomeBanner extends StatelessWidget {
  const NotHomeBanner({super.key, required this.waitingCount, required this.onRetry});

  /// How many changes still have to be sent.
  final int waitingCount;

  final VoidCallback onRetry;

  String get _whatItMeans => switch (waitingCount) {
    0 => 'You may not see everything.',
    1 => 'A change waits to be sent.',
    _ => '$waitingCount changes wait to be sent.',
  };

  @override
  Widget build(BuildContext context) => Container(
    color: context.palette.tint,
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    child: Row(
      children: [
        Expanded(
          child: Text(
            "Can't reach home. $_whatItMeans",
            style: TextStyle(color: context.palette.tintInk, fontWeight: FontWeight.w600),
          ),
        ),
        TextButton(onPressed: onRetry, child: const Text('Try again')),
      ],
    ),
  );
}
