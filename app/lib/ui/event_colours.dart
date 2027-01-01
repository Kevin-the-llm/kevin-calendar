import 'package:material_ui/material_ui.dart';

/// How an event or a calendar in one colour is drawn.
class EventColours {
  const EventColours(this.fill, this.text);

  final Color fill;

  /// Readable on [fill].
  final Color text;
}

const _lightText = Color(0xFFFFFFFF);
const _darkText = Color(0xFF1D1613);
const _black = Color(0xFF000000);

/// The colours of the API, for the cream theme.
const lightEventColours = {
  'indigo': EventColours(Color(0xFF3D4C9E), _lightText),
  'teal': EventColours(Color(0xFF17616B), _lightText),
  'plum': EventColours(Color(0xFF7A3E6E), _lightText),
  'olive': EventColours(Color(0xFF5B6B1F), _lightText),
  'brown': EventColours(Color(0xFF8A5A00), _lightText),
  'red': EventColours(Color(0xFFB3261E), _lightText),
  'rust': EventColours(Color(0xFFA8461F), _lightText),
  'green': EventColours(Color(0xFF2F6F44), _lightText),
  'blue': EventColours(Color(0xFF1F5F99), _lightText),
  'violet': EventColours(Color(0xFF6B479C), _lightText),
  'rose': EventColours(Color(0xFFA8385F), _lightText),
  'grey': EventColours(Color(0xFF5E5A57), _lightText),
};

/// The same colours for the cocoa theme.
const darkEventColours = {
  'indigo': EventColours(Color(0xFFAAB4F0), _darkText),
  'teal': EventColours(Color(0xFF7CC4CE), _darkText),
  'plum': EventColours(Color(0xFFDDA3D1), _darkText),
  'olive': EventColours(Color(0xFFBCCB78), _darkText),
  'brown': EventColours(Color(0xFFE0B25C), _darkText),
  'red': EventColours(Color(0xFFFF9C93), _darkText),
  'rust': EventColours(Color(0xFFF0A17F), _darkText),
  'green': EventColours(Color(0xFF8CCB9F), _darkText),
  'blue': EventColours(Color(0xFF8DBFEE), _darkText),
  'violet': EventColours(Color(0xFFC6ABEE), _darkText),
  'rose': EventColours(Color(0xFFF2A0BB), _darkText),
  'grey': EventColours(Color(0xFFC4BDB8), _darkText),
};

final _ownColour = RegExp(r'^#[0-9A-F]{6}$');

/// Whether the person mixed a colour of the API, which is like #C2185B then.
bool isOwnColour(String name) => _ownColour.hasMatch(name);

/// How the API writes a colour that the person mixed.
String writeOwnColour(Color colour) {
  final digits = (colour.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0');
  return '#${digits.toUpperCase()}';
}

/// A colour that the person mixed is the same in both themes. Black and white are
/// far enough apart that one of them is readable on any colour.
EventColours _mixedColours(String name) {
  final fill = Color(0xFF000000 | int.parse(name.substring(1), radix: 16));
  final luminance = fill.computeLuminance();
  final contrastOfWhite = 1.05 / (luminance + 0.05);
  final contrastOfBlack = (luminance + 0.05) / 0.05;
  return EventColours(fill, contrastOfWhite > contrastOfBlack ? _lightText : _black);
}

/// The colours for a name from the API. An unknown one, from a newer server,
/// is drawn grey.
EventColours eventColours(BuildContext context, String name) {
  if (isOwnColour(name)) return _mixedColours(name);
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final colours = isDark ? darkEventColours : lightEventColours;
  return colours[name] ?? colours['grey']!;
}

/// A colour's name to show, like "Indigo".
String colourWord(String name) {
  if (isOwnColour(name)) return 'Your own colour';
  return name[0].toUpperCase() + name.substring(1);
}
