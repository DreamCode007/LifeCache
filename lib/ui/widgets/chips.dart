import 'package:flutter/material.dart';

import '../../core/models/enums.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import 'source_icons.dart';

/// Where a claim comes from: Observed, Inferred, Self-reported, Contested or Planned.
class ProvenanceChip extends StatelessWidget {
  const ProvenanceChip(this.provenance, {super.key, this.compact = false});
  final Provenance provenance;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final color = AppColors.forProvenance(provenance);
    final dashed = provenance == Provenance.inferred || provenance == Provenance.planned;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: compact ? 7 : 9, vertical: compact ? 2 : 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: dashed ? 0.55 : 0.0), width: 1),
      ),
      child: Text(
        provenance.label,
        style: AppText.body(compact ? 10 : 11, weight: FontWeight.w700, color: color, height: 1.1),
      ),
    );
  }
}

/// Round source badge (photo, location, calendar...).
class SourceDot extends StatelessWidget {
  const SourceDot(this.source, {super.key, this.size = 26, this.background = AppColors.white, this.foreground = AppColors.ink});
  final String source;
  final double size;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: Sources.label(source),
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: background, shape: BoxShape.circle, border: Border.all(color: AppColors.white, width: 2)),
        child: Icon(iconForSource(source), size: size * 0.52, color: foreground),
      ),
    );
  }
}

/// Overlapping source badges followed by a "+N" bubble, like the avatar stack in the design.
class SourceStack extends StatelessWidget {
  const SourceStack(this.sources, {super.key, this.max = 5, this.size = 30});
  final List<String> sources;
  final int max;
  final double size;

  @override
  Widget build(BuildContext context) {
    final shown = sources.take(max).toList();
    final extra = sources.length - shown.length;
    final step = size * 0.72;
    final width = shown.isEmpty ? 0.0 : step * (shown.length - 1) + size + (extra > 0 ? step + 2 : 0);
    return SizedBox(
      width: width,
      height: size,
      child: Stack(
        children: [
          for (var i = 0; i < shown.length; i++) Positioned(left: i * step, child: SourceDot(shown[i], size: size)),
          if (extra > 0)
            Positioned(
              left: shown.length * step,
              child: Container(
                width: size,
                height: size,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: AppColors.white, shape: BoxShape.circle, border: Border.all(color: AppColors.white, width: 2)),
                child: Text('+$extra', style: AppText.body(size * 0.36, weight: FontWeight.w800, height: 1.0)),
              ),
            ),
        ],
      ),
    );
  }
}

/// A small tag with a source name such as "EXIF" or "App usage".
class SourceTag extends StatelessWidget {
  const SourceTag(this.source, {super.key});
  final String source;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(color: AppColors.tile, borderRadius: BorderRadius.circular(8)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(iconForSource(source), size: 11, color: AppColors.body),
          const SizedBox(width: 4),
          Text(Sources.chip(source), style: AppText.body(10.5, weight: FontWeight.w700, color: AppColors.body, height: 1.1)),
        ],
      ),
    );
  }
}

class ConflictTag extends StatelessWidget {
  const ConflictTag({super.key, this.label = 'Conflict'});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: AppColors.amber.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.amber, width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.priority_high_rounded, size: 11, color: AppColors.amber),
          const SizedBox(width: 2),
          Text(label, style: AppText.body(10.5, weight: FontWeight.w800, color: const Color(0xFF9A6400), height: 1.1)),
        ],
      ),
    );
  }
}
