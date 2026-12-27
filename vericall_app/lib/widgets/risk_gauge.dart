import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class RiskGauge extends StatelessWidget {
  final int score;
  final String level;

  const RiskGauge({
    super.key,
    required this.score,
    required this.level,
  });

  Color get _badgeColor {
    switch (level) {
      case 'HIGH':
        return const Color(0xFFEF4444);
      case 'MEDIUM':
        return const Color(0xFFF59E0B);
      default:
        return const Color(0xFF00B87C);
    }
  }

  @override
  Widget build(BuildContext context) {
    final clamped = score.clamp(0, 100);
    return SizedBox(
      width: 172,
      height: 172,
      child: CustomPaint(
        painter: _LightGaugePainter(
          progress: clamped == 0 ? 0.0 : math.max(0.08, clamped / 100.0),
          color: _badgeColor,
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(LucideIcons.shieldCheck, color: _badgeColor, size: 22),
              const SizedBox(height: 4),
              Text(
                '$clamped%',
                style: const TextStyle(
                  fontSize: 38,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F1D3A),
                  letterSpacing: -1.0,
                  height: 1.05,
                ),
              ),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
                decoration: BoxDecoration(
                  color: _badgeColor,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '$level RISK',
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    letterSpacing: 0.7,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LightGaugePainter extends CustomPainter {
  final double progress;
  final Color color;

  _LightGaugePainter({required this.progress, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.width / 2) - 14;
    const startAngle = math.pi * 0.72;
    const fullSweep = math.pi * 1.56;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final trackPaint = Paint()
      ..color = const Color(0xFFE4ECF7)
      ..strokeWidth = 11
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, startAngle, fullSweep, false, trackPaint);

    if (progress > 0) {
      final valuePaint = Paint()
        ..color = color
        ..strokeWidth = 11
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(rect, startAngle, fullSweep * progress, false, valuePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _LightGaugePainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}
