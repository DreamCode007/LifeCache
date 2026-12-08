import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';

/// Black stage with a headline and a pile of tiles that drops in, as in the design video.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.onDone});

  final VoidCallback onDone;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _TileSpec {
  const _TileSpec({
    required this.col,
    required this.row,
    required this.jitterX,
    required this.rotation,
    required this.color,
    required this.circle,
    required this.digit,
    required this.delay,
    required this.sizeFactor,
  });
  final int col;
  final int row;
  final double jitterX;
  final double rotation;
  final Color color;
  final bool circle;
  final int digit;
  final double delay;
  final double sizeFactor;
}

class _SplashScreenState extends State<SplashScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  late final List<_TileSpec> _tiles;
  bool _finished = false;

  static const int _cols = 5;
  static const int _rows = 4;

  @override
  void initState() {
    super.initState();
    final rng = math.Random(11);
    const palette = [AppColors.coral, AppColors.teal, AppColors.blue, AppColors.white, AppColors.coral, AppColors.teal, AppColors.blue];
    final specs = <_TileSpec>[];
    for (var r = 0; r < _rows; r++) {
      for (var c = 0; c < _cols; c++) {
        specs.add(_TileSpec(
          col: c,
          row: r,
          jitterX: (rng.nextDouble() - 0.5) * 0.18,
          rotation: (rng.nextDouble() - 0.5) * 0.9,
          color: palette[rng.nextInt(palette.length)],
          circle: rng.nextDouble() < 0.34,
          digit: rng.nextInt(10),
          delay: 0.05 + r * 0.12 + rng.nextDouble() * 0.10,
          sizeFactor: 0.92 + rng.nextDouble() * 0.2,
        ));
      }
    }
    _tiles = specs;
    _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 3600))
      ..addStatusListener((s) {
        if (s == AnimationStatus.completed) _finish();
      })
      ..forward();
  }

  void _finish() {
    if (_finished || !mounted) return;
    _finished = true;
    widget.onDone();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Widget _line(String text, double size, Interval iv, {Color? dot, bool square = false}) {
    return FadeTransition(
      opacity: CurvedAnimation(parent: _c, curve: iv),
      child: SlideTransition(
        position: Tween<Offset>(begin: const Offset(0, 0.35), end: Offset.zero).animate(CurvedAnimation(parent: _c, curve: iv)),
        child: Text.rich(
          TextSpan(children: [
            TextSpan(text: text, style: AppText.display(size, color: AppColors.white)),
            if (dot != null)
              WidgetSpan(
                alignment: PlaceholderAlignment.top,
                child: Padding(
                  padding: const EdgeInsets.only(left: 4, top: 6),
                  child: Container(
                    width: size * 0.16,
                    height: size * 0.16,
                    decoration: BoxDecoration(color: dot, shape: square ? BoxShape.rectangle : BoxShape.circle, borderRadius: square ? BorderRadius.circular(2) : null),
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _finish,
        child: LayoutBuilder(builder: (context, box) {
          final w = box.maxWidth;
          final h = box.maxHeight;
          final base = math.min(w / (_cols - 0.2), 92.0);
          final headline = (w * 0.115).clamp(30.0, 52.0);
          return Stack(
            children: [
              Positioned(
                left: 28,
                top: MediaQuery.of(context).padding.top + h * 0.09,
                right: 20,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _line('ALL', headline, const Interval(0.30, 0.52, curve: Curves.easeOutCubic), dot: AppColors.coral, square: true),
                    const SizedBox(height: 8),
                    _line('YOUR', headline, const Interval(0.36, 0.58, curve: Curves.easeOutCubic), dot: AppColors.teal),
                    const SizedBox(height: 8),
                    _line('LIFE', headline, const Interval(0.42, 0.64, curve: Curves.easeOutCubic), dot: AppColors.blue),
                    const SizedBox(height: 8),
                    _line('IS HERE', headline, const Interval(0.0, 0.22, curve: Curves.easeOutCubic), dot: AppColors.coral, square: true),
                  ],
                ),
              ),
              for (final t in _tiles) _tile(t, w, h, base),
              Positioned(
                left: 0,
                right: 0,
                bottom: MediaQuery.of(context).padding.bottom + 14,
                child: FadeTransition(
                  opacity: CurvedAnimation(parent: _c, curve: const Interval(0.7, 0.9)),
                  child: Text('Tap to continue', textAlign: TextAlign.center, style: AppText.body(12, color: AppColors.white.withValues(alpha: 0.6))),
                ),
              ),
            ],
          );
        }),
      ),
    );
  }

  Widget _tile(_TileSpec t, double w, double h, double base) {
    final size = base * t.sizeFactor;
    final restX = t.col * (w / _cols) + (w / _cols - size) / 2 + t.jitterX * size + (t.row.isOdd ? size * 0.18 : 0);
    final restY = h - size * 0.92 * (t.row + 1) - 4;
    final start = t.delay;
    final end = math.min(1.0, t.delay + 0.42);
    final anim = CurvedAnimation(parent: _c, curve: Interval(start, end, curve: Curves.bounceOut));
    return AnimatedBuilder(
      animation: anim,
      builder: (context, _) {
        final p = anim.value;
        final y = -size + (restY + size) * p;
        return Positioned(
          left: restX,
          top: y,
          child: Opacity(
            opacity: _c.value < start ? 0 : 1,
            child: Transform.rotate(
              angle: t.rotation * p,
              child: Container(
                width: size,
                height: size,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: t.color,
                  shape: t.circle ? BoxShape.circle : BoxShape.rectangle,
                  borderRadius: t.circle ? null : BorderRadius.circular(size * 0.24),
                ),
                child: Text('${t.digit}', style: AppText.display(size * 0.42, color: AppColors.ink, height: 1.0)),
              ),
            ),
          ),
        );
      },
    );
  }
}
