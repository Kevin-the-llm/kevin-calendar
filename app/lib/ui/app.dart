import 'package:material_ui/material_ui.dart';

import 'home_screen.dart';

const appTitle = 'Kevin Template';

/// The whole app: its theme, light and dark, and its first screen.
class KevinApp extends StatelessWidget {
  const KevinApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: appTitle,
      theme: _themeFor(Brightness.light),
      darkTheme: _themeFor(Brightness.dark),
      home: const HomeScreen(title: appTitle),
    );
  }

  ThemeData _themeFor(Brightness brightness) {
    return ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF17616B),
        brightness: brightness,
      ),
      fontFamily: 'Nunito',
    );
  }
}
