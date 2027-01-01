// Kevin's help with a new event: he fills it in, and the person checks it.
import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import '../data/kevin.dart';
import 'editor_rows.dart';
import 'kevin_mark.dart';
import 'look.dart';
import 'widgets.dart';

/// Home takes this many characters.
const longestForKevin = 500;

/// What Kevin filled in, and from which words.
class KevinHelp {
  KevinHelp(this.source, {required Set<DraftPart> unsure}) : unsure = {...unsure};

  /// For what Kevin read in [sentence], which the person typed.
  KevinHelp.typed(String sentence, KevinDraft draft)
    : this('You typed: $sentence', unsure: draft.unsure);

  /// Where the words came from, to show.
  final String source;

  /// The parts to look at again. One goes away when the person changes it.
  final Set<DraftPart> unsure;
}

/// Asks Kevin to read [sentence]. Returns null after telling the person why that
/// didn't work.
Future<KevinDraft?> askToFillIn(BuildContext context, CalendarData data, String sentence) async {
  if (sentence.isEmpty) {
    showMessage(context, 'First type what it is and when, like "Dinner with Sam Friday 7pm".');
    return null;
  }
  if (sentence.length > longestForKevin) {
    showMessage(context, 'That is too long for Kevin. Keep to one or two sentences.');
    return null;
  }
  return callHome(context, () => data.quickAdd(sentence));
}

/// The row under a title that lets Kevin read it.
class FillInRow extends StatelessWidget {
  const FillInRow({super.key, required this.isReading, required this.onTap});

  final bool isReading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => EditorRow(
    mark: const KevinMark(size: 20),
    onTap: isReading ? null : onTap,
    child: Semantics(
      liveRegion: isReading,
      child: Text(
        isReading ? 'Kevin is reading…' : 'Let Kevin fill this in',
        style: TextStyle(color: context.palette.accent, fontWeight: FontWeight.w700),
      ),
    ),
  );
}

/// Says that Kevin filled in the event below.
class KevinNote extends StatelessWidget {
  const KevinNote({super.key, required this.source});

  /// Where the words came from, like "You typed: Dinner with Sam".
  final String source;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    decoration: BoxDecoration(color: context.palette.tint, borderRadius: BorderRadius.circular(14)),
    child: DefaultTextStyle.merge(
      style: TextStyle(color: context.palette.tintInk),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          const KevinMark(size: 34),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                const Text(
                  'Kevin filled this in. Check it before you save.',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
                Text(source, style: const TextStyle(fontSize: 13)),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// Says under a row that Kevin guessed what is in it.
class GuessWords extends StatelessWidget {
  const GuessWords(this.part, {super.key});

  final DraftPart part;

  @override
  Widget build(BuildContext context) => Text(
    'Kevin guessed the ${part.words}',
    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: context.palette.tintInk),
  );
}

/// Draws a dashed line around something that Kevin guessed.
class GuessOutline extends StatelessWidget {
  const GuessOutline({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(foregroundPainter: _DashedOutline(context.palette.accent), child: child);
}

class _DashedOutline extends CustomPainter {
  const _DashedOutline(this.color);

  final Color color;

  static const _dash = 6.0;
  static const _gap = 4.0;
  static const _width = 2.0;

  @override
  void paint(Canvas canvas, Size size) {
    final box = (Offset.zero & size).deflate(_width / 2);
    final outline = Path()..addRRect(RRect.fromRectAndRadius(box, const Radius.circular(12)));
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = _width;
    for (final line in outline.computeMetrics()) {
      for (var from = 0.0; from < line.length; from += _dash + _gap) {
        canvas.drawPath(line.extractPath(from, from + _dash), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedOutline oldDelegate) => oldDelegate.color != color;
}
