import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/ui/look.dart';
import 'package:material_ui/material_ui.dart';

/// The contrast between two colours, as WCAG defines it.
double _contrast(Color first, Color second) {
  final lighter = max(first.computeLuminance(), second.computeLuminance());
  final darker = min(first.computeLuminance(), second.computeLuminance());
  return (lighter + 0.05) / (darker + 0.05);
}

void _expectReadable(CalPalette palette) {
  const lowestContrast = 4.5;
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
    expect(_contrast(text, background), greaterThanOrEqualTo(lowestContrast), reason: name);
  });
}

void main() {
  test('light text is readable', () => _expectReadable(CalPalette.light));

  test('dark text is readable', () => _expectReadable(CalPalette.dark));
}
