// The look of Kevin calendar: Kevin Email's cream, ink and Nunito with an
// indigo accent, so it is obvious which app you are in.
//
// Screens read colours with `context.palette`, so light and dark come from one
// place.
import 'package:material_ui/material_ui.dart';

const calendarFont = 'Nunito';

/// The indigo of the accent and of Kevin's octopus.
const indigo = Color(0xFF3D4C9E);

@immutable
class CalPalette extends ThemeExtension<CalPalette> {
  const CalPalette({
    required this.bg,
    required this.card,
    required this.ink,
    required this.soft,
    required this.edge,
    required this.hourLine,
    required this.otherMonth,
    required this.accent,
    required this.onAccent,
    required this.tint,
    required this.tintInk,
    required this.dangerInk,
    required this.good,
  });

  static const light = CalPalette(
    bg: Color(0xFFFFF6EC),
    card: Color(0xFFFFFFFF),
    ink: Color(0xFF3B2219),
    soft: Color(0xFF7A5A4C),
    edge: Color(0xFFEAD9C6),
    hourLine: Color(0xFFF3E7D8),
    otherMonth: Color(0xFFFBF3E8),
    accent: indigo,
    onAccent: Color(0xFFFFFFFF),
    tint: Color(0xFFE6E9F7),
    tintInk: Color(0xFF2A3570),
    dangerInk: Color(0xFF8C1D18),
    good: Color(0xFF2F7A4B),
  );

  static const dark = CalPalette(
    bg: Color(0xFF1D1613),
    card: Color(0xFF2A211C),
    ink: Color(0xFFF6E9DC),
    soft: Color(0xFFCDB5A6),
    edge: Color(0xFF433329),
    hourLine: Color(0xFF362A23),
    otherMonth: Color(0xFF231B17),
    accent: Color(0xFFAAB4F0),
    onAccent: Color(0xFF1A2147),
    tint: Color(0xFF2A3157),
    tintInk: Color(0xFFD5DBFA),
    dangerInk: Color(0xFFFFB4AB),
    good: Color(0xFF66BB6A),
  );

  /// The page, and what lies on top of it.
  final Color bg, card;

  /// Text, quieter text, and lines.
  final Color ink, soft, edge;

  /// The lines between hours, and the days outside a month view's month.
  final Color hourLine, otherMonth;

  final Color accent, onAccent;

  /// Kevin's notes, and the text on them.
  final Color tint, tintInk;

  final Color dangerInk, good;

  @override
  CalPalette copyWith() => this;

  @override
  CalPalette lerp(CalPalette? other, double progress) =>
      other != null && progress >= 0.5 ? other : this;
}

extension CalendarLook on BuildContext {
  CalPalette get palette => Theme.of(this).extension<CalPalette>()!;
}

/// The edge of a button, which is thick and dark while it has the focus.
WidgetStateProperty<BorderSide?> buttonEdge(CalPalette palette, [Color? usualColour]) =>
    WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.focused)) return BorderSide(color: palette.ink, width: 2);
      return usualColour == null ? null : BorderSide(color: usualColour);
    });

ThemeData calendarTheme(Brightness brightness) {
  final palette = brightness == Brightness.dark ? CalPalette.dark : CalPalette.light;
  final buttonStyle = ButtonStyle(side: buttonEdge(palette));
  return ThemeData(
    brightness: brightness,
    colorScheme: ColorScheme.fromSeed(
      seedColor: indigo,
      brightness: brightness,
      primary: palette.accent,
      onPrimary: palette.onAccent,
      surface: palette.bg,
      onSurface: palette.ink,
      onSurfaceVariant: palette.soft,
      outline: palette.edge,
      error: palette.dangerInk,
    ),
    fontFamily: calendarFont,
    scaffoldBackgroundColor: palette.bg,
    dividerColor: palette.edge,
    extensions: [palette],
    appBarTheme: AppBarTheme(
      backgroundColor: palette.bg,
      foregroundColor: palette.ink,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: TextStyle(
        fontFamily: calendarFont,
        fontSize: 20,
        fontWeight: FontWeight.w800,
        color: palette.ink,
      ),
    ),
    focusColor: palette.accent.withValues(alpha: 0.35),
    iconButtonTheme: IconButtonThemeData(style: buttonStyle),
    textButtonTheme: TextButtonThemeData(style: buttonStyle),
    filledButtonTheme: FilledButtonThemeData(style: buttonStyle),
    switchTheme: SwitchThemeData(
      thumbColor: _whenOff(palette.soft),
      trackOutlineColor: _whenOff(palette.soft),
    ),
    drawerTheme: DrawerThemeData(backgroundColor: palette.bg),
    menuTheme: MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(palette.card),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: 6)),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: palette.edge),
          ),
        ),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: palette.ink,
      actionTextColor: brightness == Brightness.dark ? indigo : CalPalette.dark.accent,
      contentTextStyle: TextStyle(
        fontFamily: calendarFont,
        color: palette.bg,
        fontWeight: FontWeight.w600,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
  );
}

/// A colour for a switch that is off. The usual one hardly shows on the card.
WidgetStateProperty<Color?> _whenOff(Color colour) => WidgetStateProperty.resolveWith(
  (states) => states.contains(WidgetState.selected) ? null : colour,
);
