import 'dart:math' as math;
import 'package:flutter/material.dart';

class SafeCircleLogo extends StatelessWidget {
  final double size;
  final bool showGlow;

  const SafeCircleLogo({
    super.key,
    this.size = 100,
    this.showGlow = true,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (showGlow)
            Container(
              width: size * 0.9,
              height: size * 0.9,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFFEF4444).withValues(alpha: 0.35),
                    blurRadius: size * 0.3,
                    spreadRadius: size * 0.05,
                  ),
                ],
              ),
            ),
          CustomPaint(
            size: Size(size, size),
            painter: _SafeCircleLogoPainter(),
          ),
        ],
      ),
    );
  }
}

class _SafeCircleLogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // ─────────────────────────────────────────────────────────────────────────
    // 1. Draw Modern Curved Protective Heraldic Shield
    // ─────────────────────────────────────────────────────────────────────────
    final shieldPath = Path();
    shieldPath.moveTo(w * 0.5, h * 0.08); // Top crest center
    // Top right curve
    shieldPath.cubicTo(
        w * 0.75, h * 0.08, w * 0.92, h * 0.16, w * 0.92, h * 0.38);
    // Right flank down to point
    shieldPath.cubicTo(
        w * 0.92, h * 0.65, w * 0.68, h * 0.88, w * 0.5, h * 0.96);
    // Left flank from point
    shieldPath.cubicTo(
        w * 0.32, h * 0.88, w * 0.08, h * 0.65, w * 0.08, h * 0.38);
    // Top left curve to center
    shieldPath.cubicTo(
        w * 0.08, h * 0.16, w * 0.25, h * 0.08, w * 0.5, h * 0.08);
    shieldPath.close();

    // Shield Body Gradient Fill
    final shieldGradient = RadialGradient(
      center: const Alignment(-0.25, -0.35),
      radius: 0.95,
      colors: const [
        Color(0xFFFF5E5E),
        Color(0xFFEF4444),
        Color(0xFFDC2626),
        Color(0xFF991B1B),
      ],
      stops: const [0.0, 0.45, 0.78, 1.0],
    );

    final shieldPaint = Paint()
      ..shader = shieldGradient.createShader(Rect.fromLTWH(0, 0, w, h))
      ..style = PaintingStyle.fill;

    // Drop shadow
    canvas.drawShadow(shieldPath, Colors.black, 10, true);
    canvas.drawPath(shieldPath, shieldPaint);

    // Inner bevel highlight stroke
    final innerStrokePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.28)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.025;
    canvas.drawPath(shieldPath, innerStrokePaint);

    // ─────────────────────────────────────────────────────────────────────────
    // 2. Interlocking Family Safety Circles (3 Interconnected Nodes)
    // ─────────────────────────────────────────────────────────────────────────
    final ringPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.20)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.035;

    final circleCenter = Offset(w * 0.5, h * 0.48);
    final ringRadius = w * 0.24;

    // Outer continuous protective orbit
    canvas.drawCircle(circleCenter, ringRadius, ringPaint);

    // 3 Connected Family Satellite Nodes
    final nodePaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;

    const angleOffset = -math.pi / 2; // Top center node
    for (int i = 0; i < 3; i++) {
      final angle = angleOffset + (i * 2 * math.pi / 3);
      final nx = circleCenter.dx + ringRadius * math.cos(angle);
      final ny = circleCenter.dy + ringRadius * math.sin(angle);
      // Outer halo
      canvas.drawCircle(
        Offset(nx, ny),
        w * 0.055,
        Paint()..color = Colors.white.withValues(alpha: 0.35),
      );
      // Solid white node
      canvas.drawCircle(Offset(nx, ny), w * 0.035, nodePaint);
    }

    // ─────────────────────────────────────────────────────────────────────────
    // 3. Central Luminous Safety Beacon / Cross Emblem
    // ─────────────────────────────────────────────────────────────────────────
    final emblemPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;

    final cx = circleCenter.dx;
    final cy = circleCenter.dy;
    final armL = w * 0.095;
    final armW = w * 0.045;

    // Vertical bar
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(cx, cy), width: armW, height: armL * 2),
        Radius.circular(armW * 0.5),
      ),
      emblemPaint,
    );
    // Horizontal bar
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(cx, cy), width: armL * 2, height: armW),
        Radius.circular(armW * 0.5),
      ),
      emblemPaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
