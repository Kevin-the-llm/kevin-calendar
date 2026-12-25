import 'package:material_ui/material_ui.dart';

import 'look.dart';

/// Kevin's octopus: the shape from Kevin Texts, white on an indigo circle. It
/// looks the same in light and dark.
class KevinMark extends StatelessWidget {
  const KevinMark({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(size: Size.square(size), painter: _KevinMarkPainter()),
  );
}

class _KevinMarkPainter extends CustomPainter {
  /// The circle is drawn 44 wide, and the octopus inside it on a 24 wide grid.
  static const _circleWidth = 44.0;

  /// Each arm as start, bend and end.
  static const _arms = [
    [Offset(7.6, 15.6), Offset(5.6, 19.4), Offset(2.9, 18.7)],
    [Offset(10.3, 16.6), Offset(9.6, 20.6), Offset(7.4, 21.4)],
    [Offset(13.7, 16.6), Offset(14.4, 20.6), Offset(16.6, 21.4)],
    [Offset(16.4, 15.6), Offset(18.4, 19.4), Offset(21.1, 18.7)],
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final indigoPaint = Paint()..color = indigo;
    final whitePaint = Paint()..color = Colors.white;
    canvas.scale(size.width / _circleWidth);
    canvas.drawCircle(const Offset(22, 22), 22, indigoPaint);
    canvas.translate(6.6, 5.7);
    canvas.scale(1.283);
    canvas.drawCircle(const Offset(12, 9), 6.6, whitePaint);
    _drawOval(canvas, const Offset(12, 14.6), 12.4, 6.2, whitePaint);
    _drawOval(canvas, const Offset(10.25, 9.7), 2.3, 2.9, indigoPaint);
    _drawOval(canvas, const Offset(13.75, 9.7), 2.3, 2.9, indigoPaint);
    _drawArms(canvas);
  }

  void _drawOval(Canvas canvas, Offset center, double width, double height, Paint paint) {
    canvas.drawOval(Rect.fromCenter(center: center, width: width, height: height), paint);
  }

  void _drawArms(Canvas canvas) {
    final armPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;
    for (final [start, bend, end] in _arms) {
      final arm = Path()
        ..moveTo(start.dx, start.dy)
        ..quadraticBezierTo(bend.dx, bend.dy, end.dx, end.dy);
      canvas.drawPath(arm, armPaint);
    }
  }

  @override
  bool shouldRepaint(_KevinMarkPainter oldDelegate) => false;
}
