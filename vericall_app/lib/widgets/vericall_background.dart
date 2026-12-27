import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Clean light sky-blue frosted backdrop with subtle blue wave ribbons.
class VeriCallBackground extends StatelessWidget {
  final Widget child;

  const VeriCallBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        const Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFFF2F7FF),
                  Color(0xFFE6F0FF),
                  Color(0xFFDCEAFF),
                ],
              ),
            ),
          ),
        ),
        const Positioned.fill(
          child: CustomPaint(painter: _LightWavePainter()),
        ),
        child,
      ],
    );
  }
}

class _LightWavePainter extends CustomPainter {
  const _LightWavePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final bottomLeft = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.92, 0.9),
        radius: 0.65,
        colors: [
          const Color(0xFF60A5FA).withValues(alpha: 0.30),
          Colors.transparent,
        ],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, bottomLeft);

    for (int i = 0; i < 4; i++) {
      final path = Path();
      final baseY = size.height * (0.78 + i * 0.045);
      path.moveTo(-40, baseY + 30);
      for (double x = -40; x <= size.width * 0.48; x += 28) {
        final t = x / (size.width * 0.48);
        final y = baseY + math.sin(t * math.pi * 1.6 + i * 0.45) * (22 + i * 4) - t * 18;
        path.lineTo(x, y);
      }
      path.lineTo(size.width * 0.48, size.height + 40);
      path.lineTo(-40, size.height + 40);
      path.close();

      final fill = Paint()
        ..color = const Color(0xFF3B82F6).withValues(alpha: 0.07 - i * 0.012)
        ..style = PaintingStyle.fill;
      canvas.drawPath(path, fill);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
