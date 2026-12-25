import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import '../data/days.dart';
import 'calendar_view.dart';
import 'dates.dart';
import 'event_details.dart';
import 'event_editor.dart';
import 'look.dart';
import 'quick_create.dart';
import 'settings_screen.dart';
import 'side_panel.dart';
import 'time_grid.dart';
import 'top_bar.dart';

/// From this width on, the side panel is beside the calendar.
const wideLayoutWidth = 1000.0;

/// The main screen: the top bar, the side panel or drawer, and a view.
class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key, required this.data, required this.onSignOut});

  final CalendarData data;
  final VoidCallback onSignOut;

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  bool _showsSidePanel = true;
  late final Timer _everyMinute;

  /// What the person picked. Null follows the settings.
  CalendarView? _pickedView;

  /// The day that the view is on. Null is today.
  DateTime? _pickedDay;

  @override
  void initState() {
    super.initState();
    // Moves the line that shows the time, and goes to the new day at midnight.
    _everyMinute = Timer.periodic(const Duration(minutes: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _everyMinute.cancel();
    super.dispose();
  }

  DateTime get _day => _pickedDay ?? widget.data.today;

  void _goToday() => setState(() => _pickedDay = null);

  void _step(CalendarView view, int steps) => setState(() => _pickedDay = view.step(_day, steps));

  void _pickView(CalendarView view) => setState(() => _pickedView = view);

  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsScreen(data: widget.data, onSignOut: widget.onSignOut),
      ),
    );
  }

  /// Opens the editor for a new event on the shown day.
  void _create() {
    final start = nextHalfHour(widget.data, _day);
    openEditor(context, widget.data, newDraft(widget.data, start));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.data,
    builder: (context, _) => LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= wideLayoutWidth;
        final view = _pickedView ?? CalendarView.atStart(widget.data.settings, isWide: isWide);
        final days = view.daysAround(_day, widget.data.settings);
        return isWide ? _buildWide(view, days) : _buildNarrow(view, days);
      },
    ),
  );

  Widget _buildWide(CalendarView view, List<DateTime> days) => Scaffold(
    body: Column(
      children: [
        WideTopBar(
          title: monthsOf(days.first, addDays(days.last, 1)),
          view: view,
          onMenu: () => setState(() => _showsSidePanel = !_showsSidePanel),
          onToday: _goToday,
          onStep: (steps) => _step(view, steps),
          onView: _pickView,
          onSettings: _openSettings,
        ),
        Expanded(
          child: Row(
            children: [
              if (_showsSidePanel)
                Container(
                  width: 248,
                  decoration: BoxDecoration(
                    border: Border(right: BorderSide(color: context.palette.edge)),
                  ),
                  child: Material(
                    type: MaterialType.transparency,
                    child: SidePanel(
                      data: widget.data,
                      top: _CreateButton(onPressed: _create),
                    ),
                  ),
                ),
              Expanded(child: _buildView(days, isWide: true)),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _buildNarrow(CalendarView view, List<DateTime> days) => Scaffold(
    key: _scaffoldKey,
    drawer: Drawer(
      child: SafeArea(
        child: SidePanel(
          data: widget.data,
          top: _DrawerTop(
            view: view,
            onView: (picked) {
              _scaffoldKey.currentState!.closeDrawer();
              _pickView(picked);
            },
            onSettings: () {
              _scaffoldKey.currentState!.closeDrawer();
              _openSettings();
            },
          ),
        ),
      ),
    ),
    floatingActionButton: _PhoneCreateButton(onPressed: _create),
    body: SafeArea(
      child: Column(
        children: [
          PhoneTopBar(
            title: monthName(days.first),
            today: widget.data.today,
            onMenu: () => _scaffoldKey.currentState!.openDrawer(),
            onToday: _goToday,
          ),
          Expanded(
            child: GestureDetector(
              onHorizontalDragEnd: (details) => _swipe(view, details),
              child: _buildView(days, isWide: false),
            ),
          ),
        ],
      ),
    ),
  );

  /// A swipe to the left goes forward.
  void _swipe(CalendarView view, DragEndDetails details) {
    const slowestSwipe = 200.0;
    final speed = details.primaryVelocity ?? 0;
    if (speed.abs() < slowestSwipe) return;
    _step(view, speed < 0 ? 1 : -1);
  }

  Widget _buildView(List<DateTime> days, {required bool isWide}) {
    _loadDays(days);
    return Column(
      children: [
        if (widget.data.cantReachHome) _NotHomeBanner(onRetry: widget.data.start),
        Expanded(
          child: TimeGrid(
            data: widget.data,
            settings: widget.data.settings,
            days: days,
            onOpen: (entry, place) =>
                showEventDetails(context, widget.data, entry, place, isWide: isWide),
            createsOnTap: isWide,
            onCreate: (start, place, {required allDay}) => openQuickCreate(
              context,
              widget.data,
              newDraft(widget.data, start, allDay: allDay),
              place,
              isWide: isWide,
            ),
          ),
        ),
      ],
    );
  }

  /// The first and last day that were asked for.
  (DateTime, DateTime)? _loadedDays;

  /// Loads the days when they changed. Building again asks for nothing.
  void _loadDays(List<DateTime> days) {
    final wantedDays = (days.first, days.last);
    if (_loadedDays == wantedDays) return;
    _loadedDays = wantedDays;
    widget.data.show(days.first, addDays(days.last, 1));
  }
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
class _PhoneCreateButton extends StatelessWidget {
  const _PhoneCreateButton({required this.onPressed});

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
class _DrawerTop extends StatelessWidget {
  const _DrawerTop({required this.view, required this.onView, required this.onSettings});

  final CalendarView view;
  final ValueChanged<CalendarView> onView;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final choice in CalendarView.values)
        ListTile(
          title: Text(choice.label),
          selected: choice == view,
          trailing: choice == view ? const Icon(Icons.check) : null,
          onTap: () => onView(choice),
        ),
      ListTile(
        leading: const Icon(Icons.settings_outlined),
        title: const Text('Settings'),
        onTap: onSettings,
      ),
    ],
  );
}

class _NotHomeBanner extends StatelessWidget {
  const _NotHomeBanner({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Container(
    color: context.palette.tint,
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    child: Row(
      children: [
        Expanded(
          child: Text(
            "Can't reach home. You may not see everything.",
            style: TextStyle(color: context.palette.tintInk, fontWeight: FontWeight.w600),
          ),
        ),
        TextButton(onPressed: onRetry, child: const Text('Try again')),
      ],
    ),
  );
}
