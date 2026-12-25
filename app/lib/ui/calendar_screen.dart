import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import '../data/days.dart';
import '../data/pending_change.dart';
import '../platform/reminder_watch.dart';
import 'calendar_view.dart';
import 'conflict_question.dart';
import 'dates.dart';
import 'day_popover.dart';
import 'event_block.dart';
import 'event_details.dart';
import 'event_editor.dart';
import 'look.dart';
import 'mini_month.dart';
import 'month_grid.dart';
import 'quick_create.dart';
import 'reminder_banner.dart';
import 'schedule_list.dart';
import 'settings_screen.dart';
import 'side_panel.dart';
import 'time_grid.dart';
import 'top_bar.dart';
import 'widgets.dart';
import 'year_grid.dart';

/// From this width on, the side panel is beside the calendar.
const wideLayoutWidth = 1000.0;

/// The main screen: the top bar, the side panel or drawer, and a view.
class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key, required this.data, required this.onSignOut, this.pageRinger});

  final CalendarData data;

  /// Shows reminders in the page itself. Null where Android shows them.
  final PageRinger? pageRinger;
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

  /// The day at the top of the schedule. Null until the person scrolls.
  DateTime? _scrolledToDay;

  /// True while the small month is under a phone's top bar.
  bool _isMonthOpen = false;

  /// The schedule starts again at the picked day each time this changes.
  int _jumps = 0;

  /// True while the question about a conflict is on the screen.
  bool _isAsking = false;

  @override
  void initState() {
    super.initState();
    // Moves the line that shows the time, and goes to the new day at midnight.
    _everyMinute = Timer.periodic(const Duration(minutes: 1), (_) => setState(() {}));
    widget.data.addListener(_tellAboutChanges);
  }

  @override
  void dispose() {
    _everyMinute.cancel();
    widget.data.removeListener(_tellAboutChanges);
    super.dispose();
  }

  /// Tells the person what became of changes that were sent later.
  void _tellAboutChanges() {
    final refusals = widget.data.takeRefusals();
    if (refusals.isNotEmpty) {
      showMessage(context, 'A change could not be saved. ${refusals.join(' ')}');
    }
    final conflict = widget.data.conflict;
    if (conflict != null && !_isAsking) unawaited(_askAbout(conflict));
  }

  Future<void> _askAbout(PendingChange conflict) async {
    _isAsking = true;
    // The screen that made the change closes first.
    await WidgetsBinding.instance.endOfFrame;
    final isAnswered = mounted && await askAboutConflict(context, widget.data, conflict);
    _isAsking = false;
    if (mounted && isAnswered) _tellAboutChanges();
  }

  DateTime get _day => _pickedDay ?? widget.data.today;

  /// Goes to [day], or to today when it is null.
  void _goTo(DateTime? day) => setState(() {
    _pickedDay = day;
    _scrolledToDay = null;
    _isMonthOpen = false;
    _jumps++;
  });

  void _goToday() => _goTo(null);

  void _step(CalendarView view, int steps, int customDays) =>
      _goTo(view.step(_scrolledToDay ?? _day, steps, customDays));

  void _pickView(CalendarView view) {
    _goTo(_scrolledToDay ?? _pickedDay);
    setState(() => _pickedView = view);
  }

  /// Opens [view] on [day], from a day or a month that was tapped.
  void _openIn(CalendarView view, DateTime day) {
    _goTo(day);
    setState(() => _pickedView = view);
  }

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
        return isWide ? _buildWide(view) : _buildNarrow(view);
      },
    ),
  );

  /// What the days on the screen are called in the top bar.
  String _titleOf(CalendarView view, {required bool isWide}) {
    final day = _scrolledToDay ?? _day;
    if (view == CalendarView.year) return '${day.year}';
    if (!isWide) return day.year == widget.data.today.year ? monthName(day) : monthAndYear(day);
    if (view == CalendarView.month || view == CalendarView.schedule) return monthAndYear(day);
    final days = view.daysAround(day, widget.data.settings, widget.data.settings.customViewDays);
    return monthsOf(days.first, addDays(days.last, 1));
  }

  Widget _buildWide(CalendarView view) => Scaffold(
    body: Column(
      children: [
        WideTopBar(
          title: _titleOf(view, isWide: true),
          view: view,
          customDays: widget.data.settings.customViewDays,
          onMenu: () => setState(() => _showsSidePanel = !_showsSidePanel),
          onToday: _goToday,
          onStep: (steps) => _step(view, steps, widget.data.settings.customViewDays),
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
                      top: _WidePanelTop(
                        data: widget.data,
                        day: _day,
                        onDay: _goTo,
                        onCreate: _create,
                      ),
                    ),
                  ),
                ),
              Expanded(child: _buildView(view, isWide: true)),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _buildNarrow(CalendarView view) => Scaffold(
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
            title: _titleOf(view, isWide: false),
            today: widget.data.today,
            isMonthOpen: _isMonthOpen,
            onTitle: () => setState(() => _isMonthOpen = !_isMonthOpen),
            onMenu: () => _scaffoldKey.currentState!.openDrawer(),
            onToday: _goToday,
          ),
          if (_isMonthOpen)
            _PullDownMonth(
              data: widget.data,
              day: _day,
              onDay: _goTo,
              onYear: () => _openIn(CalendarView.year, _day),
            ),
          Expanded(
            child: GestureDetector(
              onHorizontalDragEnd: (details) => _swipe(view, details),
              child: _buildView(view, isWide: false),
            ),
          ),
        ],
      ),
    ),
  );

  /// A swipe to the left goes forward. The schedule only scrolls.
  void _swipe(CalendarView view, DragEndDetails details) {
    const slowestSwipe = 200.0;
    final speed = details.primaryVelocity ?? 0;
    if (speed.abs() < slowestSwipe || view == CalendarView.schedule) return;
    _step(view, speed < 0 ? 1 : -1, customDaysOnPhone);
  }

  Widget _buildView(CalendarView view, {required bool isWide}) => Column(
    children: [
      if (widget.pageRinger case final pageRinger?) ReminderBanner(ringer: pageRinger),
      if (widget.data.cantReachHome)
        _NotHomeBanner(waitingCount: widget.data.waitingCount, onRetry: widget.data.refresh),
      Expanded(child: _buildDays(view, isWide: isWide)),
    ],
  );

  Widget _buildDays(CalendarView view, {required bool isWide}) {
    final settings = widget.data.settings;
    final customDays = isWide ? settings.customViewDays : customDaysOnPhone;
    final days = view.daysAround(_day, settings, customDays);
    _loadDays(days);
    void open(CalendarEntry entry, Rect place) =>
        showEventDetails(context, widget.data, entry, place, isWide: isWide);

    if (view == CalendarView.schedule) {
      return ScheduleList(
        key: ValueKey(_jumps),
        data: widget.data,
        firstDay: _day,
        onOpen: open,
        onTopDay: (day) => setState(() => _scrolledToDay = day),
      );
    }
    if (view == CalendarView.year) {
      return YearGrid(
        data: widget.data,
        year: _day.year,
        onDay: (day) => _openIn(CalendarView.day, day),
        onMonth: (month) => _openIn(CalendarView.month, month),
      );
    }
    if (view.showsWeekRows(customDays)) {
      return MonthGrid(
        data: widget.data,
        days: days,
        month: view == CalendarView.month ? _day : null,
        onOpen: open,
        onCreate: _quickCreate(isWide: isWide),
        createsOnTap: isWide,
        onDay: (day) => _openIn(CalendarView.day, day),
        onMore: (day, place) => _showWholeDay(day, place, open, isWide: isWide),
        onStep: (steps) => _step(view, steps, customDays),
      );
    }
    return TimeGrid(
      data: widget.data,
      settings: settings,
      days: days,
      onOpen: open,
      createsOnTap: isWide,
      onCreate: _quickCreate(isWide: isWide),
    );
  }

  CreateAt _quickCreate({required bool isWide}) =>
      (start, place, {required allDay}) => openQuickCreate(
        context,
        widget.data,
        newDraft(widget.data, start, allDay: allDay),
        place,
        isWide: isWide,
      );

  /// For a day whose events don't all fit. A phone opens the day itself.
  void _showWholeDay(DateTime day, Rect place, OpenEntry open, {required bool isWide}) {
    if (isWide) {
      showDayPopover(context, widget.data, day, place, onOpen: open);
    } else {
      _openIn(CalendarView.day, day);
    }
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

/// What the side panel has above the calendars.
class _WidePanelTop extends StatelessWidget {
  const _WidePanelTop({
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
class _PullDownMonth extends StatelessWidget {
  const _PullDownMonth({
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
      for (final choice in CalendarView.choices(isWide: false))
        ListTile(
          title: Text(choice.label(customDaysOnPhone)),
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
  const _NotHomeBanner({required this.waitingCount, required this.onRetry});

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
