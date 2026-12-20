import 'package:flutter/material.dart';

/// Hathore ka dasta (512 x 512 icon ke naap mein).
Path hammerHandlePath() => Path()
  ..addRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(246, 222, 26, 118), const Radius.circular(11)));

/// Hathore ka sar: baayen chapta munh, daayen keel nikalne wala panja.
Path hammerHeadPath() => Path()
  ..moveTo(208, 194)
  ..quadraticBezierTo(208, 186, 216, 186)
  ..lineTo(240, 186)
  ..lineTo(240, 192)
  ..lineTo(272, 192)
  ..quadraticBezierTo(294, 190, 306, 208)
  ..quadraticBezierTo(290, 208, 280, 226)
  ..lineTo(240, 226)
  ..lineTo(240, 232)
  ..lineTo(216, 232)
  ..quadraticBezierTo(208, 232, 208, 224)
  ..close();

/// Chhota ek-rang hathora (cards, watermark).
class HardwareMark extends StatelessWidget {
  const HardwareMark({super.key, this.size = 24, this.color = const Color(0xFF4A5F70)});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _HardwareMarkPainter(color));
}

class _HardwareMarkPainter extends CustomPainter {
  const _HardwareMarkPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // Nishaan ka dabba: x 208..306, y 186..340 — oonchai ke hisaab se, beech mein.
    final k = size.height / 154;
    canvas.save();
    canvas.translate((size.width - 98 * k) / 2, 0);
    canvas.scale(k);
    canvas.translate(-208, -186);
    final paint = Paint()
      ..isAntiAlias = true
      ..color = color;
    canvas.drawPath(Path.combine(PathOperation.union, hammerHandlePath(), hammerHeadPath()), paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _HardwareMarkPainter old) => old.color != color;
}
