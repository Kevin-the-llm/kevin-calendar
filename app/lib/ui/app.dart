// The app's frame: the theme, and either the sign-in screen, the demo or the
// person's calendar.
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import '../data/fake_calendar_api.dart';
import '../platform/home.dart';
import 'calendar_screen.dart';
import 'look.dart';
import 'pickers.dart';
import 'sign_in.dart';
import 'widgets.dart';

const appTitle = 'Kevin calendar';

class KevinCalendarApp extends StatefulWidget {
  const KevinCalendarApp({super.key, required this.home, required this.isSignedIn});

  final Home home;

  /// Whether a login from before still counts.
  final bool isSignedIn;

  @override
  State<KevinCalendarApp> createState() => _KevinCalendarAppState();
}

class _KevinCalendarAppState extends State<KevinCalendarApp> {
  final _navigatorKey = GlobalKey<NavigatorState>();

  /// What the screens show now. Null shows sign-in.
  CalendarData? _data;

  /// Null in the web app.
  AppLifecycleListener? _lifecycle;

  @override
  void initState() {
    super.initState();
    if (widget.isSignedIn) _data = _loadHome();
    // A browser tab goes on in the background, but a phone saves its battery.
    if (kIsWeb) return;
    _lifecycle = AppLifecycleListener(onHide: () => _data?.pause(), onShow: () => _data?.resume());
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    _data?.dispose();
    super.dispose();
  }

  /// The person's own calendar.
  CalendarData _loadHome() =>
      CalendarData(widget.home.api!, onSignInNeeded: _showSignIn, cache: widget.home.cache)
        ..start();

  Future<void> _signIn(String typedAddress, String email, String password) async {
    await widget.home.signIn(typedAddress, email, password);
    if (mounted) setState(() => _data = _loadHome());
  }

  void _startDemo() =>
      setState(() => _data = CalendarData(FakeCalendarApi(), onSignInNeeded: _showSignIn)..start());

  Future<void> _signOut() async {
    final isDemo = _data?.api is FakeCalendarApi;
    if (!await _agreesToLoseChanges()) return;
    if (!isDemo) await widget.home.signOut();
    _showSignIn();
  }

  /// Asks before a sign-out wipes changes that home doesn't have.
  Future<bool> _agreesToLoseChanges() async {
    final waitingCount = _data?.waitingCount ?? 0;
    if (waitingCount == 0) return true;
    final changes = waitingCount == 1 ? 'A change was' : '$waitingCount changes were';
    return askYesOrNo(
      _navigatorKey.currentContext!,
      question: '$changes not sent home yet. Signing out deletes what is only on this phone.',
      yes: 'Sign out',
      no: 'Stay signed in',
    );
  }

  /// Closes every screen and goes back to sign-in.
  void _showSignIn() {
    if (!mounted) return;
    _navigatorKey.currentState?.popUntil((route) => route.isFirst);
    final oldData = _data;
    setState(() => _data = null);
    // The screens still listen until they are gone.
    WidgetsBinding.instance.addPostFrameCallback((_) => oldData?.dispose());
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
      builder: (context, child) => SignInNeeded(onSignInNeeded: _showSignIn, child: child!),
      home: _buildFirstScreen(),
    ),
  );

  Widget _buildFirstScreen() {
    final data = _data;
    if (data == null) {
      return SignInScreen(
        onSignIn: _signIn,
        onDemo: _startDemo,
        asksAddress: !kIsWeb,
        cas: widget.home.cas,
        onUsePhoneCas: kIsWeb ? null : widget.home.usePhoneCas,
      );
    }
    return CalendarScreen(
      // A new login starts the screens over.
      key: ObjectKey(data),
      data: data,
      onSignOut: _signOut,
    );
  }
}
