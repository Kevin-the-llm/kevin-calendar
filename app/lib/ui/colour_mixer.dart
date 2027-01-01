// The dialog where a person mixes a colour that is not one of the twelve.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'event_colours.dart';
import 'look.dart';

/// Paler or darker ones are hard to see on the cards of one of the themes.
const _darkest = 0.2;
const _palest = 0.85;

/// A grey gets this much colour as soon as the person picks one.
const _usualSaturation = 0.6;

/// Asks for any colour, and starts at [startColour]. Returns it as the API writes
/// it, or null when the person goes back.
Future<String?> mixColour(BuildContext context, Color startColour) => showDialog<String>(
  context: context,
  builder: (_) => _ColourMixer(startColour: startColour),
);

class _ColourMixer extends StatefulWidget {
  const _ColourMixer({required this.startColour});

  final Color startColour;

  @override
  State<_ColourMixer> createState() => _ColourMixerState();
}

class _ColourMixerState extends State<_ColourMixer> {
  late HSLColor _mixed = HSLColor.fromColor(widget.startColour);
  late final _code = TextEditingController(text: writeOwnColour(widget.startColour));

  /// Null while the typed code is not a colour.
  late String? _colour = _code.text;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  /// Shows a colour from the sliders, also as a code.
  void _mix(HSLColor mixed) => setState(() {
    _mixed = mixed;
    _code.text = writeOwnColour(mixed.toColor());
    _colour = _code.text;
  });

  void _pickHue(double hue) {
    final isGrey = _mixed.saturation < 0.05;
    _mix(_mixed.withHue(hue).withSaturation(isGrey ? _usualSaturation : _mixed.saturation));
  }

  /// Takes a code like #C2185B, also without the # and in small letters.
  void _readCode(String text) {
    final code = '#${text.trim().replaceFirst('#', '').toUpperCase()}';
    setState(() {
      _colour = isOwnColour(code) ? code : null;
      if (_colour == null) return;
      _mixed = HSLColor.fromColor(eventColours(context, code).fill);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colour = _colour;
    return AlertDialog(
      backgroundColor: context.palette.bg,
      title: const Text('Your own colour'),
      content: SizedBox(
        width: 320,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Example(colour: colour ?? 'grey'),
              const SizedBox(height: 16),
              _LabeledSlider(label: 'Colour', value: _mixed.hue, largest: 360, onChanged: _pickHue),
              _LabeledSlider(
                label: 'Lightness',
                value: _mixed.lightness.clamp(_darkest, _palest),
                smallest: _darkest,
                largest: _palest,
                onChanged: (lightness) => _mix(_mixed.withLightness(lightness)),
              ),
              TextField(
                controller: _code,
                onChanged: _readCode,
                inputFormatters: [LengthLimitingTextInputFormatter(7)],
                decoration: InputDecoration(
                  labelText: 'Code',
                  errorText: colour == null ? 'A code looks like #C2185B' : null,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        TextButton(
          onPressed: colour == null ? null : () => Navigator.of(context).pop(colour),
          child: const Text('Use this colour'),
        ),
      ],
    );
  }
}

/// How an event looks in a colour.
class _Example extends StatelessWidget {
  const _Example({required this.colour});

  final String colour;

  @override
  Widget build(BuildContext context) {
    final colours = eventColours(context, colour);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: colours.fill, borderRadius: BorderRadius.circular(8)),
      child: Text(
        'An event looks like this',
        style: TextStyle(color: colours.text, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _LabeledSlider extends StatelessWidget {
  const _LabeledSlider({
    required this.label,
    required this.value,
    this.smallest = 0,
    required this.largest,
    required this.onChanged,
  });

  final String label;
  final double value, smallest, largest;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      SizedBox(
        width: 80,
        child: ExcludeSemantics(
          child: Text(label, style: TextStyle(color: context.palette.soft)),
        ),
      ),
      Expanded(
        child: Semantics(
          label: label,
          child: Slider(value: value, min: smallest, max: largest, onChanged: onChanged),
        ),
      ),
    ],
  );
}
