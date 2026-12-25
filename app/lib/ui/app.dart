// The app's frame: the theme, and either the sign-in screen, the demo or the
// person's calendar.
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../data/calendar_api.dart';
import '../data/fake_calendar_api.dart';
import '../data/models.dart';
import '../platform/home.dart';
import 'calendar_screen.dart';
import 'look.dart';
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

  /// What the screens use now. Null shows sign-in.
  CalendarApi? _api;
  Settings _settings = const Settings();

  @override
  void initState() {
    super.initState();
    if (widget.isSignedIn) _open(widget.home.api!);
  }

  void _open(CalendarApi api) {
    _api = api;
    _loadSettings(api);
  }

  /// Gets the person's settings, such as the theme.
  Future<void> _loadSettings(CalendarApi api) async {
    try {
      final settings = await api.settings();
      if (mounted && _api == api) setState(() => _settings = settings);
    } on SignInAgain {
      _showSignIn();
    } on Exception {
      // The defaults do until home can be reached.
    }
  }

  Future<void> _signIn(String typedAddress, String email, String password) async {
    await widget.home.signIn(typedAddress, email, password);
    if (mounted) setState(() => _open(widget.home.api!));
  }

  void _startDemo() => setState(() => _open(FakeCalendarApi()));

  Future<void> _signOut() async {
    final isDemo = _api is FakeCalendarApi;
    if (!isDemo) await widget.home.signOut();
    _showSignIn();
  }

  /// Closes every screen and goes back to sign-in.
  void _showSignIn() {
    if (!mounted) return;
    _navigatorKey.currentState?.popUntil((route) => route.isFirst);
    setState(() {
      _api = null;
      _settings = const Settings();
    });
  }

  ThemeMode get _themeMode => switch (_settings.theme) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    _ => ThemeMode.system,
  };

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: appTitle,
      debugShowCheckedModeBanner: false,
      navigatorKey: _navigatorKey,
      theme: calendarTheme(Brightness.light),
      darkTheme: calendarTheme(Brightness.dark),
      themeMode: _themeMode,
      builder: (context, child) => SignInNeeded(onSignInNeeded: _showSignIn, child: child!),
      home: _buildFirstScreen(),
    );
  }

  Widget _buildFirstScreen() {
    final api = _api;
    if (api == null) {
      return SignInScreen(
        onSignIn: _signIn,
        onDemo: _startDemo,
        asksAddress: !kIsWeb,
        cas: widget.home.cas,
        onUsePhoneCas: kIsWeb ? null : widget.home.usePhoneCas,
      );
    }
    return CalendarScreen(
      // A new client starts the screens over.
      key: ObjectKey(api),
      api: api,
      settings: _settings,
      onSettings: (settings) => setState(() => _settings = settings),
      onSignOut: _signOut,
    );
  }
}
