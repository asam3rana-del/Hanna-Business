import 'package:flutter/material.dart';

/// Hanna Software Series — Business ka HD logo (app icon jaisa, series ka andaaz): kaala background,
/// patli gold ring, gold "H" ke do sutoon, beech mein chhoti dukaan.
/// Asal design: app_icon/hanna_business_icon.svg (512 x 512) — yahan usi naap se CustomPaint.
class HannaBusinessLogo extends StatelessWidget {
  const HannaBusinessLogo({super.key, this.size = 64, this.glow = false});

  final double size;

  /// Gold chamak (hero / license / about par).
  final bool glow;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.22),
        boxShadow: [
          if (glow) BoxShadow(color: const Color(0xFFE3B861).withValues(alpha: 0.35), blurRadius: size * 0.4),
          BoxShadow(color: Colors.black.withValues(alpha: 0.28), blurRadius: size * 0.12, offset: Offset(0, size * 0.04)),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.22),
        child: CustomPaint(size: Size.square(size), painter: const _LogoPainter()),
      ),
    );
  }
}

class _LogoPainter extends CustomPainter {
  const _LogoPainter();

  Paint _vgrad(Rect r, List<Color> colors, [List<double>? stops]) => Paint()
    ..isAntiAlias = true
    ..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: colors, stops: stops)
        .createShader(r);

  /// SVG ke saye jaisa (neeche 5, blur 6).
  void _shadow(Canvas canvas, RRect r) {
    canvas.drawRRect(
      r.shift(const Offset(0, 5)),
      Paint()
        ..isAntiAlias = true
        ..color = Colors.black.withValues(alpha: 0.5)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 512, size.height / 512);
    const full = Rect.fromLTWH(0, 0, 512, 512);

    // Background: kaala radial (Hanna series: har app ka apna rang)
    canvas.drawRect(
      full,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(0, -0.24),
          radius: 0.75,
          colors: [Color(0xFF3A3630), Color(0xFF1E1C1A), Color(0xFF070707)],
          stops: [0, 0.6, 1],
        ).createShader(full),
    );

    // Patli gold ring
    canvas.drawCircle(
      const Offset(256, 256),
      222,
      Paint()
        ..isAntiAlias = true
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFFBE7A6), Color(0xFFE1B45A), Color(0xFFB98632), Color(0xFFF3D58C)],
          stops: [0, 0.45, 0.75, 1],
        ).createShader(const Rect.fromLTWH(34, 34, 444, 444)),
    );

    // Gold "H" sutoon
    final left = RRect.fromRectAndRadius(const Rect.fromLTWH(136, 124, 60, 264), const Radius.circular(30));
    final right = RRect.fromRectAndRadius(const Rect.fromLTWH(316, 124, 60, 264), const Radius.circular(30));
    const goldV = [Color(0xFFFCEBB3), Color(0xFFDDAE52), Color(0xFFA9772A)];
    _shadow(canvas, left);
    _shadow(canvas, right);
    canvas.drawRRect(left, _vgrad(left.outerRect, goldV, const [0, 0.5, 1]));
    canvas.drawRRect(right, _vgrad(right.outerRect, goldV, const [0, 0.5, 1]));

    // Beech mein dukaan: chhajja, darwaza, khirki
    const cream = [Color(0xFFFFFBF7), Color(0xFFF1DCD3)];
    final shop = Path()..addRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(210, 222, 92, 112), const Radius.circular(6)));
    const r = Radius.circular(14.5);
    final awning = Path()
      ..moveTo(214, 178)
      ..lineTo(298, 178)
      ..lineTo(314, 222)
      ..arcToPoint(const Offset(285, 222), radius: r)
      ..arcToPoint(const Offset(256, 222), radius: r)
      ..arcToPoint(const Offset(227, 222), radius: r)
      ..arcToPoint(const Offset(198, 222), radius: r)
      ..close();
    for (final s in [shop, awning]) {
      canvas.drawPath(
        s.shift(const Offset(0, 5)),
        Paint()
          ..isAntiAlias = true
          ..color = Colors.black.withValues(alpha: 0.4)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
    }
    canvas.drawPath(shop, _vgrad(const Rect.fromLTWH(210, 222, 92, 112), cream));
    final dark = Paint()
      ..isAntiAlias = true
      ..color = const Color(0xFF2A2620);
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(222, 254, 28, 80), const Radius.circular(4)), dark);
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(261, 254, 30, 32), const Radius.circular(4)), dark);
    canvas.drawPath(awning, _vgrad(const Rect.fromLTWH(198, 178, 116, 59), const [Color(0xFFFFE09A), Color(0xFFE8962B)]));
    final line = Paint()
      ..isAntiAlias = true
      ..color = const Color(0xFF8A5A12)
      ..strokeWidth = 3;
    canvas.drawLine(const Offset(235, 178), const Offset(227, 222), line);
    canvas.drawLine(const Offset(256, 178), const Offset(256, 222), line);
    canvas.drawLine(const Offset(277, 178), const Offset(285, 222), line);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _LogoPainter old) => false;
}
