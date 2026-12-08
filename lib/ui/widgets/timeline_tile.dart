import 'package:flutter/material.dart';

import '../../core/models/enums.dart';
import '../../core/models/timeline.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/utils/time_utils.dart';
import 'chips.dart';
import 'confidence_ring.dart';

/// One node of the vertical timeline: time, a confidence ring on the rail, and a card.
class TimelineRow extends StatelessWidget {
  const TimelineRow({super.key, required this.node, required this.onTap, this.first = false, this.last = false});

  final TimelineNode node;
  final VoidCallback onTap;
  final bool first;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final prov = node.provenance;
    final color = AppColors.forProvenance(prov);
    final dashed = prov == Provenance.inferred || prov == Provenance.planned;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 46,
            child: Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Text(TimeUtils.hhmm(node.tEpoch), style: AppText.mono(12.5, color: AppColors.body)),
            ),
          ),
          SizedBox(
            width: 38,
            child: Column(
              children: [
                Container(width: 2, height: 8, color: first ? Colors.transparent : AppColors.line),
                ConfidenceRing(value: node.confidence, color: color, size: 34, dashed: dashed, stroke: 3.5),
                Expanded(child: Container(width: 2, color: last ? Colors.transparent : AppColors.line)),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12, left: 4),
              child: Material(
                color: AppColors.white,
                borderRadius: BorderRadius.circular(18),
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: onTap,
                  child: Container(
                    padding: const EdgeInsets.all(13),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: prov == Provenance.contested ? AppColors.amber : Colors.transparent, width: 1.5),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(node.label, style: AppText.body(14.5, weight: FontWeight.w700, height: 1.25)),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            ProvenanceChip(prov, compact: true),
                            for (final s in node.sources.take(3)) SourceTag(s),
                            if (node.rule != null) _RuleTag(node.rule!),
                            if (node.hasConflict) const ConflictTag(),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RuleTag extends StatelessWidget {
  const _RuleTag(this.rule);
  final String rule;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(color: AppColors.blue.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(8)),
      child: Text(rule, style: AppText.mono(10.5, color: AppColors.blue)),
    );
  }
}

/// An uncertainty gap between two nodes: nothing is known, and we say so.
class GapRow extends StatelessWidget {
  const GapRow({super.key, required this.gap});
  final GapBar gap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          const SizedBox(width: 46),
          SizedBox(
            width: 38,
            child: Center(
              child: CustomPaint(size: const Size(2, 40), painter: _DashedLine()),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${TimeUtils.duration(gap.seconds)} with no signals',
              style: AppText.body(12, color: AppColors.mute, weight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

class _DashedLine extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = AppColors.mute.withValues(alpha: 0.6)
      ..strokeWidth = 2;
    var y = 0.0;
    while (y < size.height) {
      canvas.drawLine(Offset(size.width / 2, y), Offset(size.width / 2, y + 4), p);
      y += 8;
    }
  }

  @override
  bool shouldRepaint(_DashedLine old) => false;
}
