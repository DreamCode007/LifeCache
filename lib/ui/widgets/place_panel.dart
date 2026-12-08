import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/utils/geo_utils.dart';

class PlacePoint {
  const PlacePoint({required this.label, required this.lat, required this.lon, required this.sigmaM, required this.color});
  final String label;
  final double lat;
  final double lon;
  final double sigmaM;
  final Color color;
}

/// A tiny offline "map": where each claim puts you, with its accuracy circle, and how far apart
/// the claims are. No tiles, no network.
class PlacePanel extends StatelessWidget {
  const PlacePanel({super.key, required this.points, this.height = 190});
  final List<PlacePoint> points;
  final double height;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: CustomPaint(painter: _PlacePainter(points)),
      ),
    );
  }
}

class _PlacePainter extends CustomPainter {
  _PlacePainter(this.points);
  final List<PlacePoint> points;

  void _text(Canvas canvas, String text, Offset at, {Color color = AppColors.body, double size = 11, bool center = true}) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: AppText.body(size, weight: FontWeight.w700, color: color, height: 1.1)),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: 120);
    tp.paint(canvas, center ? at - Offset(tp.width / 2, 0) : at);
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFFE6F1FA));
    final grid = Paint()
      ..color = AppColors.white.withValues(alpha: 0.9)
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;
    for (var i = 1; i < 6; i++) {
      canvas.drawLine(Offset(size.width * i / 6, 0), Offset(size.width * i / 6, size.height), grid);
    }
    for (var i = 1; i < 4; i++) {
      canvas.drawLine(Offset(0, size.height * i / 4), Offset(size.width, size.height * i / 4), grid);
    }
    if (points.isEmpty) return;

    final lat0 = points.fold<double>(0, (a, p) => a + p.lat) / points.length;
    final lon0 = points.fold<double>(0, (a, p) => a + p.lon) / points.length;
    final kx = 111320.0 * math.cos(lat0 * math.pi / 180);
    const ky = 110574.0;
    final xy = [for (final p in points) Offset((p.lon - lon0) * kx, -(p.lat - lat0) * ky)];
    var extent = 60.0;
    for (var i = 0; i < points.length; i++) {
      extent = math.max(extent, math.max(xy[i].dx.abs(), xy[i].dy.abs()) + points[i].sigmaM);
    }
    final scale = math.min(size.width / 2 - 34, size.height / 2 - 30) / extent;
    final c = Offset(size.width / 2, size.height / 2);
    Offset at(int i) => c + xy[i] * scale;

    // Lines first, so points sit on top. Label each line with the distance.
    for (var i = 0; i < points.length; i++) {
      for (var j = i + 1; j < points.length; j++) {
        final d = haversineM(points[i].lat, points[i].lon, points[j].lat, points[j].lon);
        if (d < 30) continue;
        final line = Paint()
          ..color = AppColors.amber
          ..strokeWidth = 1.6;
        final a = at(i);
        final b = at(j);
        final len = (b - a).distance;
        if (len < 1) continue;
        final dir = (b - a) / len;
        var t = 0.0;
        while (t < len) {
          canvas.drawLine(a + dir * t, a + dir * math.min(t + 5, len), line);
          t += 9;
        }
        _text(canvas, d >= 1000 ? '${(d / 1000).toStringAsFixed(1)} km' : '${d.round()} m', (a + b) / 2 + const Offset(0, -14), color: const Color(0xFF9A6400));
      }
    }
    for (var i = 0; i < points.length; i++) {
      final p = points[i];
      final o = at(i);
      final r = math.max(7.0, p.sigmaM * scale);
      canvas.drawCircle(o, r, Paint()..color = p.color.withValues(alpha: 0.18));
      canvas.drawCircle(o, r, Paint()
        ..color = p.color.withValues(alpha: 0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2);
      canvas.drawCircle(o, 5.5, Paint()..color = p.color);
      canvas.drawCircle(o, 5.5, Paint()
        ..color = AppColors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2);
      _text(canvas, p.label, o + Offset(0, math.max(r, 7) + 4), color: AppColors.ink);
    }
  }

  @override
  bool shouldRepaint(_PlacePainter old) => old.points != points;
}
