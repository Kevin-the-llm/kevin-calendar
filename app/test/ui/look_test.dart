import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/ui/event_colours.dart';
import 'package:kevincalendar/ui/look.dart';
import 'package:material_ui/material_ui.dart';

/// The contrast between two colours, as WCAG defines it.
double _contrast(Color first, Color second) {
  final lighter = max(first.computeLuminance(), second.computeLuminance());
  final darker = min(first.computeLuminance(), second.computeLuminance());
  return (lighter + 0.05) / (darker + 0.05);
}

/// What WCAG asks for text of a normal size.
const _lowestContrast = 4.5;

void _expectReadable(CalPalette palette) {
  final textOnBackground = {
    'ink on the page': (palette.ink, palette.bg),
    'ink on a card': (palette.ink, palette.card),
    'soft on the page': (palette.soft, palette.bg),
    'soft on a card': (palette.soft, palette.card),
    'accent on the page': (palette.accent, palette.bg),
    'text on the accent': (palette.onAccent, palette.accent),
    'text on the tint': (palette.tintInk, palette.tint),
    'danger on the page': (palette.dangerInk, palette.bg),
  };
  textOnBackground.forEach((name, colours) {
    final (text, background) = colours;
    expect(_contrast(text, background), greaterThanOrEqualTo(_lowestContrast), reason: name);
  });
}

void main() {
  test('light text is readable', () => _expectReadable(CalPalette.light));

  test('dark text is readable', () => _expectReadable(CalPalette.dark));

  test('words on every event colour are readable', () {
    for (final colours in [lightEventColours, darkEventColours]) {
      expect(colours, hasLength(12));
      colours.forEach((name, colour) {
        final contrast = _contrast(colour.text, colour.fill);
        expect(contrast, greaterThanOrEqualTo(_lowestContrast), reason: name);
      });
    }
  });

  testWidgets('words on a colour that a person mixed are readable', (tester) async {
    await tester.pumpWidget(const SizedBox());
    final context = tester.element(find.byType(SizedBox));
    for (var red = 0; red <= 255; red += 51) {
      for (var green = 0; green <= 255; green += 51) {
        for (var blue = 0; blue <= 255; blue += 51) {
          final mixed = Color.fromARGB(255, red, green, blue);
          final colours = eventColours(context, writeOwnColour(mixed));
          expect(colours.fill, mixed);
          final contrast = _contrast(colours.text, colours.fill);
          expect(contrast, greaterThanOrEqualTo(_lowestContrast), reason: '$mixed');
        }
      }
    }
  });
}
