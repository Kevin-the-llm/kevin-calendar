import 'package:material_ui/material_ui.dart';

import 'look.dart';

/// Draws a ring on [child] while something in it has the keyboard's focus. The
/// ring is dark and light, so it shows on every colour.
class FocusRing extends StatefulWidget {
  const FocusRing({super.key, required this.radius, required this.child});

  final double radius;
  final Widget child;

  @override
  State<FocusRing> createState() => _FocusRingState();
}

class _FocusRingState extends State<FocusRing> {
  bool _hasFocus = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addHighlightModeListener(_onModeChanged);
  }

  @override
  void dispose() {
    FocusManager.instance.removeHighlightModeListener(_onModeChanged);
    super.dispose();
  }

  void _onModeChanged(FocusHighlightMode mode) => setState(() {});

  @override
  Widget build(BuildContext context) {
    // Someone who taps or clicks sees what they do without it.
    final usesKeys = FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
    final isShown = _hasFocus && usesKeys;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      includeSemantics: false,
      onFocusChange: (hasFocus) => setState(() => _hasFocus = hasFocus),
      child: CustomPaint(
        foregroundPainter: isShown ? _RingPainter(context.palette, widget.radius) : null,
        child: widget.child,
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter(this.palette, this.radius);

  final CalPalette palette;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    _drawLine(canvas, size, inset: 3, color: palette.card);
    _drawLine(canvas, size, inset: 1, color: palette.ink);
  }

  void _drawLine(Canvas canvas, Size size, {required double inset, required Color color}) {
    final box = (Offset.zero & size).deflate(inset);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawRRect(RRect.fromRectAndRadius(box, Radius.circular(radius)), paint);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.palette != palette || old.radius != radius;
}
