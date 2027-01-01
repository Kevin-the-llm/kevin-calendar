import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import '../data/days.dart';
import '../data/pending_change.dart';
import '../platform/printer.dart';
import '../platform/reminder_watch.dart';
import 'add_calendar.dart';
import 'arrow_keys.dart';
import 'ask_kevin.dart';
import 'calendar_panels.dart';
import 'calendar_view.dart';
import 'conflict_question.dart';
import 'dates.dart';
import 'day_popover.dart';
import 'empty_place.dart';
import 'event_block.dart';
import 'event_changes.dart';
import 'event_details.dart';
import 'event_editor.dart';
import 'household_banner.dart';
import 'invitations_panel.dart';
import 'keyboard_shortcuts.dart';
import 'look.dart';
import 'month_grid.dart';
import 'pickers.dart';
import 'print_page.dart';
import 'quick_create.dart';
import 'reminder_banner.dart';
import 'schedule_list.dart';
import 'search_view.dart';
import 'settings_screen.dart';
import 'side_panel.dart';
import 'task_changes.dart';
import 'time_grid.dart';
import 'top_bar.dart';
import 'travel_question.dart';
import 'widgets.dart';
import 'year_grid.dart';

/// From this width on, the side panel is beside the calendar.
const wideLayoutWidth = 1000.0;

/// The width of what can be beside the days.
const _sidePanelWidth = 248.0;
const _kevinWidth = 328.0;

/// A view, and how many days it has when that is not fixed.
typedef _DrawnView = ({CalendarView view, int customDays});

/// The main screen: the top bar, the side panel or drawer, and a view.
class CalendarScreen extends StatefulWidget {
  const CalendarScreen({
    super.key,
    required this.data,
    required this.onSignOut,
    this.pageRinger,
    this.dayToShow,
  });

  final CalendarData data;

  /// Shows reminders in the page itself. Null where Android shows them.
  final PageRinger? pageRinger;

  /// A day that was tapped outside of the app. The screen takes it and sets null.
  final ValueNotifier<DateTime?>? dayToShow;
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

  /// True while the search is in place of the days, on a wide screen.
  bool _isSearching = false;

  /// True while the questions to Kevin are beside the days, on a wide screen.
  bool _showsKevin = false;

  /// True while the question about a conflict is on the screen.
  bool _isAsking = false;

  /// How many days fit beside each other. Fewer with large text.
  int _mostDays = DateTime.daysPerWeek;

  final _daysFocus = FocusNode(debugLabel: 'days');

  @override
  void initState() {
    super.initState();
    // Moves the line that shows the time, and goes to the new day at midnight.
    _everyMinute = Timer.periodic(const Duration(minutes: 1), (_) => setState(() {}));
    widget.data.addListener(_tellAboutChanges);
    _takeTappedDay();
    widget.dayToShow?.addListener(_showTappedDay);
  }

  @override
  void dispose() {
    _everyMinute.cancel();
    _daysFocus.dispose();
    widget.data.removeListener(_tellAboutChanges);
    widget.dayToShow?.removeListener(_showTappedDay);
    super.dispose();
  }

  void _showTappedDay() => setState(_takeTappedDay);

  /// Goes to the day that was tapped outside of the app, if there is one.
  void _takeTappedDay() {
    final day = widget.dayToShow?.value;
    if (day == null) return;
    widget.dayToShow!.value = null;
    _pickedDay = day;
    _pickedView = CalendarView.day;
    _scrolledToDay = null;
    _isMonthOpen = false;
    _isSearching = false;
  }

  /// Tells the person what became of changes that were sent later.
  void _tellAboutChanges() {
    final refusals = widget.data.takeRefusals();
    if (refusals.isNotEmpty) {
      showMessage(context, 'A change could not be saved. ${refusals.join(' ')}');
    }
    for (final calendar in widget.data.takeNewlyShared()) {
      showMessage(context, '${calendar.owner.name} shared ${calendar.name} with you');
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
    _isSearching = false;
    _jumps++;
  });

  void _goToday() => _goTo(null);

  void _step(_DrawnView drawn, int steps) =>
      _goTo(drawn.view.step(_scrolledToDay ?? _day, steps, drawn.customDays));

  /// The view as it is drawn: a week that doesn't fit is a few days.
  _DrawnView _drawnView(CalendarView view, {required bool isWide}) {
    final settings = widget.data.settings;
    final customDays = isWide ? settings.customViewDays : customDaysOnPhone;
    final isGrid = view == CalendarView.week || view == CalendarView.custom;
    final hasRoom = view.daysAround(_day, settings, customDays).length <= _mostDays;
    if (!isGrid || view.showsWeekRows(customDays) || hasRoom) {
      return (view: view, customDays: customDays);
    }
    return (view: CalendarView.custom, customDays: _mostDays);
  }

  /// The width that the days have on a wide screen of [width].
  double _daysWidth(double width) {
    var daysWidth = width;
    if (_showsSidePanel) daysWidth -= _sidePanelWidth;
    if (_showsKevin) daysWidth -= _kevinWidth;
    return daysWidth;
  }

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

  /// Prints the days that [drawn] shows.
  Future<void> _print(_DrawnView drawn) async {
    final day = _scrolledToDay ?? _day;
    final days = drawn.view.daysAround(day, widget.data.settings, drawn.customDays);
    // The schedule may be scrolled to days that are not loaded to the end.
    await widget.data.showAlso(days.first, addDays(days.last, 1));
    if (!mounted) return;
    final page = writePrintPage(widget.data, drawn.view, days, day: day);
    final isOpen = await printer.printPage(page.html, title: page.title, isWide: page.isWide);
    if (mounted && !isOpen) showMessage(context, "This device can't print.");
  }

  void _openSearch({required bool isWide}) {
    if (isWide) {
      setState(() => _isSearching = true);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          body: SafeArea(
            child: SearchView(
              data: widget.data,
              onOpen: (entry, place) => _openFound(context, entry, place, isWide: false),
              onClose: () => Navigator.of(context).pop(),
            ),
          ),
        ),
      ),
    );
  }

  /// Shows what was found, and its day behind the search.
  void _openFound(BuildContext context, CalendarEntry entry, Rect place, {required bool isWide}) {
    _goTo(dayOf(entry.start));
    setState(() => _isSearching = isWide);
    showEventDetails(context, widget.data, entry, place, isWide: isWide);
  }

  /// Null when Kevin is off, so no button offers him.
  VoidCallback? _kevinAction({required bool isWide}) {
    if (!widget.data.settings.kevin) return null;
    if (isWide) return () => setState(() => _showsKevin = !_showsKevin);
    return () => openAskKevin(
      context,
      widget.data,
      (entry, place) => _openFromKevin(entry, place, isWide: false),
    );
  }

  /// Shows an event that Kevin used, and its day behind it.
  void _openFromKevin(CalendarEntry entry, Rect place, {required bool isWide}) {
    _goTo(dayOf(entry.start));
    showEventDetails(context, widget.data, entry, place, isWide: isWide);
  }

  Future<void> _askForDay() async {
    final day = await pickDay(context, _day, widget.data);
    if (day != null) _goTo(day);
  }

  Map<LogicalKeyboardKey, VoidCallback> _keyActions(_DrawnView drawn, {required bool isWide}) {
    void forward() => _step(drawn, 1);
    void back() => _step(drawn, -1);
    void walk() => walkInto(_daysFocus);
    return {
      LogicalKeyboardKey.arrowUp: walk,
      LogicalKeyboardKey.arrowDown: walk,
      LogicalKeyboardKey.arrowLeft: walk,
      LogicalKeyboardKey.arrowRight: walk,
      LogicalKeyboardKey.keyD: () => _pickView(CalendarView.day),
      LogicalKeyboardKey.digit1: () => _pickView(CalendarView.day),
      LogicalKeyboardKey.keyW: () => _pickView(CalendarView.week),
      LogicalKeyboardKey.digit2: () => _pickView(CalendarView.week),
      LogicalKeyboardKey.keyM: () => _pickView(CalendarView.month),
      LogicalKeyboardKey.digit3: () => _pickView(CalendarView.month),
      LogicalKeyboardKey.keyX: () => _pickView(CalendarView.custom),
      LogicalKeyboardKey.digit4: () => _pickView(CalendarView.custom),
      LogicalKeyboardKey.keyA: () => _pickView(CalendarView.schedule),
      LogicalKeyboardKey.digit5: () => _pickView(CalendarView.schedule),
      LogicalKeyboardKey.keyY: () => _pickView(CalendarView.year),
      LogicalKeyboardKey.keyT: _goToday,
      LogicalKeyboardKey.keyJ: forward,
      LogicalKeyboardKey.keyN: forward,
      LogicalKeyboardKey.keyK: back,
      LogicalKeyboardKey.keyP: back,
      LogicalKeyboardKey.keyG: _askForDay,
      LogicalKeyboardKey.keyC: _create,
      if (widget.data.settings.kevin) LogicalKeyboardKey.keyQ: () => _openQuickAdd(isWide: isWide),
      LogicalKeyboardKey.keyR: widget.data.refresh,
      LogicalKeyboardKey.keyS: _openSettings,
      LogicalKeyboardKey.slash: () => _openSearch(isWide: isWide),
      LogicalKeyboardKey.add: () => addCalendar(context, widget.data),
      LogicalKeyboardKey.question: () =>
          showKeyboardHelp(context, hasKevin: widget.data.settings.kevin),
      if (_isSearching) LogicalKeyboardKey.escape: () => setState(() => _isSearching = false),
    };
  }

  /// Opens the editor for a new event on the shown day.
  void _create() {
    final start = nextHalfHour(widget.data, _day);
    openEditor(context, widget.data, newDraft(widget.data, start));
  }

  /// Opens the box for a title in the middle, to type a sentence for Kevin.
  void _openQuickAdd({required bool isWide}) {
    final middle = MediaQuery.sizeOf(context).center(Offset.zero);
    final draft = newDraft(widget.data, nextHalfHour(widget.data, _day));
    openQuickCreate(context, widget.data, draft, middle & Size.zero, isWide: isWide);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.data,
    builder: (context, _) => LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= wideLayoutWidth;
        final view = _pickedView ?? CalendarView.atStart(widget.data.settings, isWide: isWide);
        final daysWidth = isWide ? _daysWidth(constraints.maxWidth) : constraints.maxWidth;
        _mostDays = mostDaysIn(daysWidth, MediaQuery.textScalerOf(context).scale(14) / 14);
        return KeyboardShortcuts(
          actions: _keyActions(_drawnView(view, isWide: isWide), isWide: isWide),
          onUndo: pressUndo,
          onPrint: () => _print(_drawnView(view, isWide: isWide)),
          child: isWide ? _buildWide(view) : _buildNarrow(view),
        );
      },
    ),
  );

  /// What the days on the screen are called in the top bar.
  String _titleOf(CalendarView view, {required bool isWide}) {
    final day = _scrolledToDay ?? _day;
    if (view == CalendarView.year) return '${day.year}';
    if (!isWide) return day.year == widget.data.today.year ? monthName(day) : monthAndYear(day);
    if (view == CalendarView.month || view == CalendarView.schedule) return monthAndYear(day);
    final drawn = _drawnView(view, isWide: true);
    final days = drawn.view.daysAround(day, widget.data.settings, drawn.customDays);
    return monthsOf(days.first, addDays(days.last, 1));
  }

  Widget _buildWide(CalendarView view) {
    final drawn = _drawnView(view, isWide: true);
    return Scaffold(
      body: Column(
        children: [
          WideTopBar(
            title: _titleOf(view, isWide: true),
            view: view,
            customDays: widget.data.settings.customViewDays,
            onMenu: () => setState(() => _showsSidePanel = !_showsSidePanel),
            onToday: _goToday,
            period: drawn.view.period(drawn.customDays),
            onStep: (steps) => _step(drawn, steps),
            onView: _pickView,
            invitations: InvitationsButton(data: widget.data, isWide: true),
            onSearch: () => _openSearch(isWide: true),
            onPrint: () => _print(drawn),
            onKevin: _kevinAction(isWide: true),
            onSettings: _openSettings,
          ),
          Expanded(
            child: Row(
              children: [
                if (_showsSidePanel)
                  Container(
                    width: _sidePanelWidth,
                    decoration: BoxDecoration(
                      border: Border(right: BorderSide(color: context.palette.edge)),
                    ),
                    child: Material(
                      type: MaterialType.transparency,
                      child: SidePanel(
                        data: widget.data,
                        top: WidePanelTop(
                          data: widget.data,
                          day: _day,
                          onDay: _goTo,
                          onCreate: _create,
                        ),
                      ),
                    ),
                  ),
                Expanded(child: _isSearching ? _buildSearch() : _buildView(view, isWide: true)),
                if (_showsKevin && widget.data.settings.kevin) _buildKevin(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildKevin() => Container(
    width: _kevinWidth,
    decoration: BoxDecoration(
      border: Border(left: BorderSide(color: context.palette.edge)),
    ),
    child: AskKevin(
      data: widget.data,
      isWide: true,
      onOpen: (entry, place) => _openFromKevin(entry, place, isWide: true),
      onClose: () => setState(() => _showsKevin = false),
    ),
  );

  Widget _buildSearch() => SearchView(
    data: widget.data,
    onOpen: (entry, place) => _openFound(context, entry, place, isWide: true),
    onClose: () => setState(() => _isSearching = false),
  );

  Widget _buildNarrow(CalendarView view) => Scaffold(
    key: _scaffoldKey,
    drawer: Drawer(
      child: SafeArea(
        child: SidePanel(
          data: widget.data,
          top: DrawerTop(
            view: view,
            onView: (picked) {
              _scaffoldKey.currentState!.closeDrawer();
              _pickView(picked);
            },
            onPrint: () {
              _scaffoldKey.currentState!.closeDrawer();
              _print(_drawnView(view, isWide: false));
            },
            onSettings: () {
              _scaffoldKey.currentState!.closeDrawer();
              _openSettings();
            },
          ),
        ),
      ),
    ),
    floatingActionButton: PhoneCreateButton(onPressed: _create),
    body: SafeArea(
      child: Column(
        children: [
          PhoneTopBar(
            title: _titleOf(view, isWide: false),
            today: widget.data.today,
            isMonthOpen: _isMonthOpen,
            onTitle: () => setState(() => _isMonthOpen = !_isMonthOpen),
            onMenu: () => _scaffoldKey.currentState!.openDrawer(),
            invitations: InvitationsButton(data: widget.data, isWide: false),
            onSearch: () => _openSearch(isWide: false),
            onKevin: _kevinAction(isWide: false),
            onToday: _goToday,
          ),
          if (_isMonthOpen)
            PullDownMonth(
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
    _step(_drawnView(view, isWide: false), speed < 0 ? 1 : -1);
  }

  Widget _buildView(CalendarView view, {required bool isWide}) => Column(
    children: [
      if (widget.pageRinger case final pageRinger?) ReminderBanner(ringer: pageRinger),
      if (widget.data.cantReachHome)
        NotHomeBanner(waitingCount: widget.data.waitingCount, onRetry: widget.data.refresh)
      else
        TravelQuestion(
          data: widget.data,
          child: HouseholdBanner(data: widget.data),
        ),
      Expanded(
        child: ArrowKeys(
          focusNode: _daysFocus,
          child: _buildDays(_drawnView(view, isWide: isWide), isWide: isWide),
        ),
      ),
    ],
  );

  Widget _buildDays(_DrawnView drawn, {required bool isWide}) {
    final (:view, :customDays) = drawn;
    final settings = widget.data.settings;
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
        onMove: _move,
        createsOnTap: isWide,
        onDay: (day) => _openIn(CalendarView.day, day),
        onMore: (day, place) => _showWholeDay(day, place, open, isWide: isWide),
        onStep: (steps) => _step(drawn, steps),
      );
    }
    return TimeGrid(
      data: widget.data,
      settings: settings,
      days: days,
      onOpen: open,
      createsOnTap: isWide,
      onCreate: _quickCreate(isWide: isWide),
      onMove: _move,
    );
  }

  Future<void> _move(CalendarEntry entry, DateTime start, DateTime end) {
    if (entry.task case final task?) {
      final time = task.time == null ? null : writeTimeOfDay(start);
      return moveTask(context, widget.data, task, dayOf(start), time);
    }
    return moveEntry(context, widget.data, entry, start, end);
  }

  CreateAt _quickCreate({required bool isWide}) => (start, place, {required allDay, end}) {
    final draft = newDraft(widget.data, start, allDay: allDay);
    if (end != null) draft.end = end;
    return openQuickCreate(context, widget.data, draft, place, isWide: isWide);
  };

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
