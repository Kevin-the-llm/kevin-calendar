// The app's frame: the theme, and either the sign-in screen, the demo or the
// person's calendar.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:kevin_shared_login/kevin_shared_login.dart';
import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import '../data/calendar_file.dart';
import '../data/days.dart';
import '../data/event_link.dart';
import '../data/fake_calendar_api.dart';
import '../platform/channel.dart';
import '../platform/file_picker_android.dart';
import '../platform/home.dart';
import '../platform/home_widgets.dart';
import '../platform/notices.dart';
import '../platform/reminder_watch.dart';
import 'calendar_screen.dart';
import 'debug_log.dart';
import 'event_details.dart';
import 'event_editor.dart';
import 'event_from_link.dart';
import 'import_screen.dart';
import 'look.dart';
import 'pickers.dart';
import 'sign_in.dart';
import 'widgets.dart';

const appTitle = 'Kevin calendar';

class KevinCalendarApp extends StatefulWidget {
  const KevinCalendarApp({
    super.key,
    required this.home,
    required this.isSignedIn,
    this.eventLink,
    this.now = DateTime.now,
  });

  final Home home;

  /// Whether a login from before still counts.
  final bool isSignedIn;

  /// The event in the page's address, when another Kevin app opened the website.
  final EventLink? eventLink;

  /// The clock. Tests have one that stands still.
  final DateTime Function() now;

  @override
  State<KevinCalendarApp> createState() => _KevinCalendarAppState();
}

class _KevinCalendarAppState extends State<KevinCalendarApp> {
  final _navigatorKey = GlobalKey<NavigatorState>();

  /// What the screens show now. Null shows sign-in.
  CalendarData? _data;

  /// Done once [_data] has loaded, or could not.
  Future<void> _starting = Future.value();
  ReminderWatch? _reminderWatch;

  /// Null where there is no home screen, and in the demo.
  HomeWidgets? _homeWidgets;

  /// The day that was tapped on the home screen, until the calendar shows it.
  final _dayToShow = ValueNotifier<DateTime?>(null);

  /// A calendar file that another app shared before the person signed in.
  CalendarFile? _waitingFile;

  /// An event from another Kevin app, until the person is signed in.
  late EventLink? _waitingLink = widget.eventLink;

  /// Asking the other Kevin apps for a login. True when this app then opened.
  Future<bool>? _borrowing;

  /// Why another app's login could not be used, for the sign-in screen.
  String? _borrowProblem;

  /// True from the start until the other apps have answered for the first time.
  /// The sign-in screen would only flash by.
  bool _isFirstLook = false;

  /// Meanwhile another app can still have a login, which must not come back.
  bool _isSigningOut = false;

  late final AppLifecycleListener _lifecycle;

  /// False while the phone runs this without a screen, for SyncJob.kt.
  bool _isVisible = false;

  bool get _isDemo => _data?.api is FakeCalendarApi;

  @override
  void initState() {
    super.initState();
    // A browser tab goes on in the background, but a phone saves its battery.
    _isVisible = !onAndroid || _isOnScreen(WidgetsBinding.instance.lifecycleState);
    _lifecycle = AppLifecycleListener(onStateChange: _changeVisibility);
    if (onAndroid) platformChannel.setMethodCallHandler(_answerAndroid);
    unawaited(widget.home.sharedLogin?.startLending(_makeLender()));
    if (widget.isSignedIn) {
      _open(_makeHomeData());
    } else {
      _isFirstLook = widget.home.sharedLogin != null;
      _lookForLogin();
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    final ringer = _reminderWatch?.ringer;
    _reminderWatch?.stop();
    _homeWidgets?.stop();
    _dayToShow.dispose();
    if (ringer is PageRinger) ringer.dispose();
    _data?.dispose();
    super.dispose();
  }

  bool _isOnScreen(AppLifecycleState? state) =>
      state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;

  void _changeVisibility(AppLifecycleState state) {
    final isVisible = !onAndroid || _isOnScreen(state);
    if (isVisible == _isVisible) return;
    _isVisible = isVisible;
    if (isVisible) {
      unawaited(_data?.resume());
      unawaited(_askForNoticesOnce());
      _lookForLogin();
    } else {
      _data?.pause();
    }
  }

  /// What the Android side asks: see Bridge.kt.
  Future<void> _answerAndroid(MethodCall call) async {
    switch (call.method) {
      case 'sync':
        await _data?.refresh();
        await _reminderWatch?.plan();
        // Android may stop the app as soon as this is done.
        await _data?.loadTasks();
        await _homeWidgets?.show();
      case 'openEvent':
        final arguments = call.arguments as Map;
        final start = DateTime.fromMillisecondsSinceEpoch(arguments['start'] as int, isUtc: true);
        await _openEvent(arguments['event_id'] as String, start);
      case 'openDay':
        _openDay(readDayOrClockTime(call.arguments as String));
      case 'createEvent':
        await _createEvent();
      case 'openFile':
        final file = call.arguments as Map?;
        if (file == null) {
          showMessage(_navigatorKey.currentContext!, fileNotReadableWords);
          return;
        }
        _waitingFile = readAndroidFile(file);
        _importWaitingFile();
      case 'openLink':
        _waitingLink = EventLink.read(call.arguments as String);
        _openWaitingLink();
    }
  }

  /// Shows the event of a reminder that was tapped.
  Future<void> _openEvent(String eventId, DateTime start) async {
    final data = _data;
    if (data == null) return;
    // The app may only just have started.
    if (data.findEntry(eventId, start) == null) await data.refresh();
    final entry = data.findEntry(eventId, start);
    final navigator = _navigatorKey.currentState;
    if (entry == null || navigator == null || !navigator.mounted) return;
    await showEventDetails(navigator.context, data, entry, Rect.zero, isWide: false);
  }

  /// Shows a day that was tapped on the home screen.
  void _openDay(DateTime day) {
    // An open editor stays, because its event may not be saved.
    _navigatorKey.currentState?.popUntil(
      (route) => route.isFirst || route.popDisposition == RoutePopDisposition.doNotPop,
    );
    _dayToShow.value = day;
  }

  /// Opens the editor for a new event, from the home screen.
  Future<void> _createEvent() async {
    final data = _data;
    if (data == null) return;
    await _waitForCalendars(data);
    final navigator = _navigatorKey.currentState;
    // The person can have signed out meanwhile.
    if (data != _data || navigator == null || !navigator.mounted) return;
    await openEditor(navigator.context, data, newDraft(data, nextHalfHour(data, data.today)));
  }

  /// Waits until there is a calendar for a new event. The app may only just have
  /// started.
  Future<void> _waitForCalendars(CalendarData data) async {
    final isThere = Completer<void>();
    void check() {
      if (data.calendars.isNotEmpty && !isThere.isCompleted) isThere.complete();
    }

    data.addListener(check);
    check();
    await isThere.future;
    data.removeListener(check);
  }

  /// Opens the import for a file that another app shared.
  void _importWaitingFile() {
    // The app may only just have started, or show the sign-in screen.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final data = _data;
      final file = _waitingFile;
      final navigator = _navigatorKey.currentState;
      if (data == null || file == null || navigator == null) return;
      _waitingFile = null;
      unawaited(openImport(navigator.context, data, file: file));
    });
  }

  /// Opens the editor for an event that another Kevin app found.
  void _openWaitingLink() {
    // The app may only just have started, or show the sign-in screen.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final data = _data;
      if (data == null || _waitingLink == null) return;
      // The draft needs the person's calendars and settings.
      await _starting;
      final link = _waitingLink;
      final navigator = _navigatorKey.currentState;
      if (!mounted || data != _data || link == null || navigator == null) return;
      _waitingLink = null;
      if (data.defaultCalendar == null) {
        showMessage(navigator.context, "Home can't be reached. Try again from the email later.");
        return;
      }
      await openFromLink(navigator.context, data, link);
    });
    // The callback waits for a frame, and a screen that stands still has none.
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  /// The person's own calendar.
  CalendarData _makeHomeData() => CalendarData(
    widget.home.api!,
    onSignInNeeded: _askForLogin,
    cache: widget.home.cache,
    now: widget.now,
  );

  /// Loads a calendar, and starts reminding of what is in it.
  void _open(CalendarData data) {
    _data = data;
    _borrowProblem = null;
    _starting = data.start(listens: _isVisible);
    // The demo must not ring once it is closed.
    final ringer = onAndroid && !_isDemo ? const AndroidRinger() : PageRinger(now: widget.now);
    _reminderWatch = ReminderWatch(data, ringer);
    if (onAndroid && !_isDemo) _homeWidgets = HomeWidgets(data);
    unawaited(_askForNoticesOnce());
    _importWaitingFile();
    _openWaitingLink();
    _offerCrashReport();
  }

  void _offerCrashReport() {
    // The demo has no home to send it to.
    if (_isDemo) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final data = _data;
      final navigator = _navigatorKey.currentState;
      if (data != null && navigator != null) offerCrashReport(navigator.context, data);
    });
  }

  /// Android asks once whether reminders may show. A browser only asks after a
  /// click, in the settings.
  Future<void> _askForNoticesOnce() async {
    if (!onAndroid || !_isVisible || _data == null || _isDemo) return;
    if (await readNoticeState() == NoticeState.canAsk) await askForNotices();
  }

  /// Opens the calendar with the login of another Kevin app, if there is one.
  /// Only while the person looks at the app: after a sign-out of all the apps,
  /// one in the background must not find a login that is about to end.
  void _lookForLogin() {
    if (!_isVisible || _isSigningOut || _data != null || _borrowing != null) return;
    if (widget.home.sharedLogin == null) return;
    _borrowing = _borrowLogin().whenComplete(() => _borrowing = null);
  }

  Future<bool> _borrowLogin() async {
    final result = await widget.home.borrowLogin();
    // The person can have started the demo meanwhile.
    if (!mounted || _data != null) return false;
    setState(() {
      _isFirstLook = false;
      _borrowProblem = _wordsForBorrowing(result);
      if (result == BorrowResult.borrowed) _open(_makeHomeData());
    });
    return result == BorrowResult.borrowed;
  }

  String? _wordsForBorrowing(BorrowResult result) => switch (result) {
    BorrowResult.borrowed || BorrowResult.nothing => null,
    BorrowResult.notHome =>
      "You are signed in to another Kevin app, but Kevin can't be reached. Are you at home or on "
          'the VPN?',
    BorrowResult.notAllowed =>
      "The account of your other Kevin apps can't use $appTitle. Sign in with another one.",
  };

  Future<void> _signIn(String typedAddress, String email, String password) async {
    // Two logins at the same time would mix up whose calendar is kept.
    final hasBorrowed = await _borrowing ?? false;
    if (hasBorrowed) return;
    await widget.home.signIn(typedAddress, email, password);
    if (mounted) setState(() => _open(_makeHomeData()));
  }

  void _startDemo() {
    final api = FakeCalendarApi(now: widget.now, hasTasks: true);
    setState(() => _open(CalendarData(api, onSignInNeeded: _showSignIn, now: widget.now)));
  }

  /// Signs out this app and the other Kevin apps on the phone.
  Future<void> _signOut() async {
    if (_isDemo) {
      _showSignIn();
      return;
    }
    final sharedLogin = widget.home.sharedLogin;
    final otherCount = await sharedLogin?.countOtherWaitingChanges() ?? 0;
    if (!await _agreesToLoseChanges(otherCount)) return;
    _isSigningOut = true;
    await _signOutHere();
    final stillSignedIn = await sharedLogin?.signOutOthers() ?? const [];
    _isSigningOut = false;
    if (stillSignedIn.isEmpty || !mounted) return;
    showMessage(
      _navigatorKey.currentContext!,
      'Another Kevin app did not answer. Open it to sign out there too.',
    );
  }

  Future<void> _signOutHere() async {
    // Before the phone forgets its reminders and widgets, so that none come back.
    _reminderWatch?.stop();
    _homeWidgets?.stop();
    await widget.home.signOut();
    _showSignIn();
  }

  /// How this app answers the other Kevin apps.
  LoginLender _makeLender() => LoginLender(
    lend: widget.home.lendLogin,
    countWaitingChanges: () async => _isDemo ? 0 : _data?.waitingCount ?? 0,
    signOut: _signOutForOtherApp,
  );

  Future<void> _signOutForOtherApp() async {
    await _borrowing;
    // The demo has no login to end.
    if (_data == null || _isDemo) return;
    _isSigningOut = true;
    await _signOutHere();
    _isSigningOut = false;
  }

  /// Asks before a sign-out wipes changes that home doesn't have, here or in
  /// the other Kevin apps.
  Future<bool> _agreesToLoseChanges(int otherCount) async {
    final waitingCount = (_data?.waitingCount ?? 0) + otherCount;
    if (waitingCount == 0) return true;
    final changes = waitingCount == 1 ? 'A change was' : '$waitingCount changes were';
    return askYesOrNo(
      _navigatorKey.currentContext!,
      question: '$changes not sent home yet. Signing out deletes what is only on this phone.',
      yes: 'Sign out',
      no: 'Stay signed in',
    );
  }

  /// The login has expired. Another Kevin app may have a newer one.
  void _askForLogin() {
    _showSignIn();
    _lookForLogin();
  }

  /// Closes every screen and goes back to sign-in.
  void _showSignIn() {
    if (!mounted) return;
    _navigatorKey.currentState?.popUntil((route) => route.isFirst);
    final oldData = _data;
    final oldRinger = _reminderWatch?.ringer;
    _reminderWatch?.stop();
    _reminderWatch = null;
    _homeWidgets?.stop();
    _homeWidgets = null;
    _dayToShow.value = null;
    setState(() => _data = null);
    // The screens still listen until they are gone.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      oldData?.dispose();
      if (oldRinger is PageRinger) oldRinger.dispose();
    });
  }

  ThemeMode get _themeMode => switch (_data?.settings.theme) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    _ => ThemeMode.system,
  };

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    // Any change can be a new theme. Null never changes.
    listenable: Listenable.merge([_data]),
    builder: (context, _) => MaterialApp(
      title: appTitle,
      debugShowCheckedModeBanner: false,
      navigatorKey: _navigatorKey,
      theme: calendarTheme(Brightness.light),
      darkTheme: calendarTheme(Brightness.dark),
      themeMode: _themeMode,
      builder: (context, child) => SignInNeeded(onSignInNeeded: _askForLogin, child: child!),
      home: _buildFirstScreen(),
    ),
  );

  Widget _buildFirstScreen() {
    final data = _data;
    if (data == null) {
      if (_isFirstLook) return const Scaffold(body: Center(child: CircularProgressIndicator()));
      return SignInScreen(
        onSignIn: _signIn,
        onDemo: _startDemo,
        asksAddress: !kIsWeb,
        cas: widget.home.cas,
        borrowProblem: _borrowProblem,
        onUsePhoneCas: kIsWeb ? null : widget.home.usePhoneCas,
      );
    }
    final ringer = _reminderWatch?.ringer;
    return CalendarScreen(
      // A new login starts the screens over.
      key: ObjectKey(data),
      data: data,
      onSignOut: _signOut,
      dayToShow: _dayToShow,
      pageRinger: ringer is PageRinger ? ringer : null,
    );
  }
}
