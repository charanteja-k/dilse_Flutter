import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';

/// Crisp vector renderer for the official 4-color Google "G" emblem,
/// custom DilSe "d"-note kinetic mark, and concentric monochrome pulse rings.
/// Pure presentation only (AGENTS.md Invariant 3).
class GoogleBrandMark extends StatelessWidget {
  final double size;

  const GoogleBrandMark({super.key, required this.size});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _GoogleBrandMarkPainter(),
      ),
    );
  }
}

class _GoogleBrandMarkPainter extends CustomPainter {
  static const Color _googleBlue = Color(0xFF4285F4);
  static const Color _googleRed = Color(0xFFEA4335);
  static const Color _googleYellow = Color(0xFFFBBC05);
  static const Color _googleGreen = Color(0xFF34A853);

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final outerR = math.min(cx, cy) * 0.94;
    final strokeW = outerR * 0.40;
    final midR = outerR - strokeW / 2;
    final arcRect = Rect.fromCircle(center: Offset(cx, cy), radius: midR);

    Paint ringPaint(Color color) => Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeW
      ..strokeCap = StrokeCap.butt;

    double rad(double deg) => deg * math.pi / 180.0;

    // Top-right to top-left red arc (-148 deg to -42 deg)
    canvas.drawArc(
      arcRect,
      rad(-150),
      rad(110),
      false,
      ringPaint(_googleRed),
    );

    // Left yellow arc (146 deg to 212 deg)
    canvas.drawArc(
      arcRect,
      rad(145),
      rad(68),
      false,
      ringPaint(_googleYellow),
    );

    // Bottom green arc (36 deg to 148 deg)
    canvas.drawArc(
      arcRect,
      rad(34),
      rad(114),
      false,
      ringPaint(_googleGreen),
    );

    // Right blue arc (-4 deg to +44 deg) + horizontal blue bar
    canvas.drawArc(
      arcRect,
      rad(-4),
      rad(48),
      false,
      ringPaint(_googleBlue),
    );

    final barPaint = Paint()
      ..color = _googleBlue
      ..style = PaintingStyle.fill;
    final barTop = cy - strokeW * 0.48;
    final barHeight = strokeW * 0.96;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(cx, barTop, outerR * 0.96, barHeight),
        Radius.circular(barHeight * 0.16),
      ),
      barPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _GoogleBrandMarkPainter oldDelegate) => false;
}

/// CustomPainter rendering the DilSe "d"-note mark with synchronized
/// Act-1 reverse-curve stroke tracing and single-path solid silhouette crossfade.
class DilSeLogoPainter extends CustomPainter {
  final Color color;
  final double traceProgress;
  final double fillProgress;

  const DilSeLogoPainter({
    required this.color,
    required this.traceProgress,
    required this.fillProgress,
  });

  static Path _buildTracePath() {
    // Normalized 84x86 space (shifted by -8,-8 from 8..92 x 8..94)
    return Path()
      ..moveTo(35.4, 38.1)
      ..arcToPoint(
        const Offset(48.6, 57.0),
        radius: const Radius.circular(20.1),
        largeArc: true,
        clockwise: false,
      )
      ..lineTo(48.5, 13.5)
      ..cubicTo(57.0, 16.5, 68.0, 21.5, 75.0, 20.5);
  }

  static Path _buildSolidSilhouettePath() {
    return Path()
      ..moveTo(40.2, 34.34)
      ..arcToPoint(
        const Offset(54.0, 57.0),
        radius: const Radius.circular(25.5),
        largeArc: true,
        clockwise: false,
      )
      ..lineTo(54.0, 26.5)
      ..cubicTo(58.5, 23.5, 67.5, 34.5, 78.5, 22.0)
      ..cubicTo(80.5, 20.0, 79.5, 17.5, 76.0, 17.0)
      ..cubicTo(62.0, 14.5, 52.0, 6.5, 43.0, 2.0)
      ..lineTo(43.0, 59.42)
      ..arcToPoint(
        const Offset(40.2, 48.10),
        radius: const Radius.circular(14.7),
        largeArc: true,
        clockwise: true,
      )
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 84.0;
    final sy = size.height / 86.0;
    final scale = math.min(sx, sy);

    canvas.save();
    canvas.translate(
      (size.width - 84.0 * scale) / 2,
      (size.height - 86.0 * scale) / 2,
    );
    canvas.scale(scale, scale);

    final traceAlpha = (1.0 - fillProgress).clamp(0.0, 1.0);
    if (traceAlpha > 0.01 && traceProgress > 0.0) {
      final tracePath = _buildTracePath();
      final tracePaint = Paint()
        ..color = color.withValues(alpha: traceAlpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 10.8
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;

      for (final PathMetric metric in tracePath.computeMetrics()) {
        final len = metric.length * traceProgress.clamp(0.0, 1.0);
        if (len > 0) {
          canvas.drawPath(metric.extractPath(0, len), tracePaint);
        }
      }
    }

    if (fillProgress > 0.01) {
      final solidPaint = Paint()
        ..color = color.withValues(alpha: fillProgress.clamp(0.0, 1.0))
        ..style = PaintingStyle.fill;
      canvas.drawPath(_buildSolidSilhouettePath(), solidPaint);
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant DilSeLogoPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.traceProgress != traceProgress ||
        oldDelegate.fillProgress != fillProgress;
  }
}

/// Option-A subtle monochrome pulse rings expanding behind the hero lockup.
class PulseRingsPainter extends CustomPainter {
  final Color color;
  final double phase;
  final double opacity;

  const PulseRingsPainter({
    required this.color,
    required this.phase,
    required this.opacity,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (opacity <= 0.01) return;
    final center = Offset(size.width / 2, size.height / 2);
    final maxR = math.min(size.width, size.height) * 0.48;
    final baseR = maxR * 0.42;

    for (final shift in [0.0, 0.5]) {
      final t = (phase + shift) % 1.0;
      final radius = baseR + (maxR - baseR) * t;
      final ringAlpha = ((1.0 - t) * 0.26 * opacity).clamp(0.0, 1.0);
      final paint = Paint()
        ..color = color.withValues(alpha: ringAlpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.25;
      canvas.drawCircle(center, radius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant PulseRingsPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.phase != phase ||
        oldDelegate.opacity != opacity;
  }
}
