import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Lightweight 60fps falling snow overlay (pointer-transparent) for the entire app.
class SnowfallOverlay extends StatefulWidget {
  final Widget child;
  final int flakeCount;

  const SnowfallOverlay({super.key, required this.child, this.flakeCount = 42});

  @override
  State<SnowfallOverlay> createState() => _SnowfallOverlayState();
}

class _SnowfallOverlayState extends State<SnowfallOverlay>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late List<_SnowFlake> _flakes;

  @override
  void initState() {
    super.initState();
    final rng = math.Random(20261225);
    _flakes = List.generate(widget.flakeCount, (_) {
      return _SnowFlake(
        xFraction: rng.nextDouble(),
        yOffset: rng.nextDouble(),
        radius: 1.8 + rng.nextDouble() * 3.4,
        speed: 0.25 + rng.nextDouble() * 0.55,
        swayAmp: 0.012 + rng.nextDouble() * 0.025,
        swayFreq: 1.0 + rng.nextDouble() * 2.0,
        phase: rng.nextDouble() * math.pi * 2,
        opacity: 0.45 + rng.nextDouble() * 0.45,
        isCrystal: rng.nextDouble() > 0.72,
      );
    });

    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        widget.child,
        Positioned.fill(
          child: IgnorePointer(
            ignoring: true,
            child: RepaintBoundary(
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, _) {
                  return CustomPaint(
                    painter: _SnowPainter(
                      flakes: _flakes,
                      progress: _controller.value,
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SnowFlake {
  final double xFraction;
  final double yOffset;
  final double radius;
  final double speed;
  final double swayAmp;
  final double swayFreq;
  final double phase;
  final double opacity;
  final bool isCrystal;

  const _SnowFlake({
    required this.xFraction,
    required this.yOffset,
    required this.radius,
    required this.speed,
    required this.swayAmp,
    required this.swayFreq,
    required this.phase,
    required this.opacity,
    required this.isCrystal,
  });
}

class _SnowPainter extends CustomPainter {
  final List<_SnowFlake> flakes;
  final double progress;

  _SnowPainter({required this.flakes, required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    final circlePaint = Paint()..style = PaintingStyle.fill;
    final haloPaint = Paint()..style = PaintingStyle.fill;

    for (final f in flakes) {
      final yNorm = (f.yOffset + progress * f.speed) % 1.0;
      final xSway =
          math.sin((progress * math.pi * 2 * f.swayFreq) + f.phase) * f.swayAmp;
      final x = ((f.xFraction + xSway) % 1.0) * size.width;
      final y = yNorm * size.height;

      // Subtle soft ice glow
      haloPaint.color = const Color(
        0xFFBAE6FD,
      ).withValues(alpha: f.opacity * 0.45);
      canvas.drawCircle(Offset(x, y), f.radius * 1.55, haloPaint);

      // Pure snow core
      circlePaint.color = Colors.white.withValues(alpha: f.opacity);
      canvas.drawCircle(Offset(x, y), f.radius, circlePaint);

      if (f.isCrystal && f.radius >= 3.2) {
        final crossPaint = Paint()
          ..color = Colors.white.withValues(alpha: f.opacity * 0.85)
          ..strokeWidth = 1.0
          ..strokeCap = StrokeCap.round;
        final arm = f.radius * 1.35;
        canvas.drawLine(Offset(x - arm, y), Offset(x + arm, y), crossPaint);
        canvas.drawLine(Offset(x, y - arm), Offset(x, y + arm), crossPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SnowPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

/// Compact twinkling Christmas lights & evergreen garland strip for headers.
class ChristmasLightsGarland extends StatefulWidget {
  final double height;

  const ChristmasLightsGarland({super.key, this.height = 16});

  @override
  State<ChristmasLightsGarland> createState() => _ChristmasLightsGarlandState();
}

class _ChristmasLightsGarlandState extends State<ChristmasLightsGarland>
    with SingleTickerProviderStateMixin {
  late AnimationController _twinkleController;

  @override
  void initState() {
    super.initState();
    _twinkleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _twinkleController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: widget.height,
      child: AnimatedBuilder(
        animation: _twinkleController,
        builder: (context, _) {
          return CustomPaint(
            painter: _GarlandPainter(twinkle: _twinkleController.value),
          );
        },
      ),
    );
  }
}

class _GarlandPainter extends CustomPainter {
  final double twinkle;
  static const List<Color> _bulbColors = [
    Color(0xFFEF4444), // Red
    Color(0xFFFACC15), // Gold
    Color(0xFF22C55E), // Pine Green
    Color(0xFF38BDF8), // Ice Blue
  ];

  _GarlandPainter({required this.twinkle});

  @override
  void paint(Canvas canvas, Size size) {
    final wirePaint = Paint()
      ..color = const Color(0xFF166534)
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke;

    const double step = 28.0;
    final wirePath = Path()..moveTo(0, 2);
    for (double x = 0; x < size.width; x += step) {
      wirePath.quadraticBezierTo(x + step / 2, size.height * 0.65, x + step, 2);
    }
    canvas.drawPath(wirePath, wirePaint);

    int idx = 0;
    for (double x = step / 2; x < size.width; x += step) {
      final baseColor = _bulbColors[idx % _bulbColors.length];
      final isEven = idx.isEven;
      final glowAlpha = isEven
          ? (0.35 + twinkle * 0.5)
          : (0.85 - twinkle * 0.5);
      final cy = size.height * 0.45;

      canvas.drawCircle(
        Offset(x, cy + 2),
        5.5,
        Paint()..color = baseColor.withValues(alpha: glowAlpha * 0.45),
      );
      canvas.drawCircle(
        Offset(x, cy + 2),
        3.2,
        Paint()
          ..color = baseColor.withValues(
            alpha: (0.75 + glowAlpha * 0.25).clamp(0.0, 1.0),
          ),
      );
      idx++;
    }
  }

  @override
  bool shouldRepaint(covariant _GarlandPainter oldDelegate) =>
      oldDelegate.twinkle != twinkle;
}
