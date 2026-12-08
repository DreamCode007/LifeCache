import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';

/// Ring that shows how sure we are. Solid for observed claims, dashed for inferred ones.
class ConfidenceRing extends StatelessWidget {
  const ConfidenceRing({
    super.key,
    required this.value,
    required this.color,
    this.size = 44,
    this.dashed = false,
    this.showNumber = true,
    this.stroke = 4,
    this.textColor,
  });

  final double value;
  final Color color;
  final double size;
  final bool dashed;
  final bool showNumber;
  final double stroke;
  final Color? textColor;

  @override
  Widget build(BuildContext context) {
    final pct = (value.clamp(0.0, 1.0) * 100).round();
    return Semantics(
      label: 'Confidence $pct percent',
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _RingPainter(value: value.clamp(0.0, 1.0), color: color, dashed: dashed, stroke: stroke),
          child: showNumber
              ? Center(
                  child: Text(
                    '$pct',
                    style: AppText.body(size * 0.30, weight: FontWeight.w800, color: textColor ?? AppColors.ink, height: 1.0),
                  ),
                )
              : null,
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.value, required this.color, required this.dashed, required this.stroke});

  final double value;
  final Color color;
  final bool dashed;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final c = rect.center;
    final r = (math.min(size.width, size.height) - stroke) / 2;
    final track = Paint()
      ..color = color.withValues(alpha: 0.16)
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    final arc = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = dashed ? StrokeCap.butt : StrokeCap.round
      ..strokeWidth = stroke;
    canvas.drawCircle(c, r, track);
    final sweepTotal = 2 * math.pi * value;
    if (!dashed) {
      canvas.drawArc(Rect.fromCircle(center: c, radius: r), -math.pi / 2, sweepTotal, false, arc);
      return;
    }
    // Dashed: short arcs separated by gaps, so "inferred" reads differently from "observed".
    const dash = 0.22;
    const gap = 0.14;
    var a = 0.0;
    while (a < sweepTotal) {
      final len = math.min(dash, sweepTotal - a);
      canvas.drawArc(Rect.fromCircle(center: c, radius: r), -math.pi / 2 + a, len, false, arc);
      a += dash + gap;
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.value != value || old.color != color || old.dashed != dashed || old.stroke != stroke;
}
