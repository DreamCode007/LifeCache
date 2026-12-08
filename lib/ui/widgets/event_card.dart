import 'package:flutter/material.dart';

import '../../core/models/enums.dart';
import '../../core/models/graph.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/utils/time_utils.dart';
import '../../pipeline/assembler.dart';
import 'source_icons.dart';

/// A tile in the category sheet: a coloured thumbnail, the name with a status dot and a mono
/// sub-line, like the people cards in the design.
class EventCard extends StatelessWidget {
  const EventCard({super.key, required this.event, required this.color, required this.tall, required this.onTap});

  final LifeEvent event;
  final Color color;
  final bool tall;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final prov = Assembler.provenanceOf(event.status);
    final dot = AppColors.forProvenance(prov == Provenance.observed ? Provenance.selfReported : prov);
    final start = TimeUtils.hhmm(event.tStart);
    final pct = (event.confidence * 100).round();
    return Material(
      color: AppColors.tile,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                height: tall ? 118 : 84,
                width: double.infinity,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [color, Color.lerp(color, AppColors.ink, 0.28)!],
                  ),
                ),
                child: Stack(
                  children: [
                    Center(child: Icon(iconForEventKind(event.kind), size: tall ? 40 : 32, color: AppColors.white.withValues(alpha: 0.92))),
                    if (event.status == EventStatus.planned)
                      Positioned(
                        left: 8,
                        top: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(color: AppColors.white.withValues(alpha: 0.9), borderRadius: BorderRadius.circular(8)),
                          child: Text('PLANNED', style: AppText.label(8.5, color: AppColors.body)),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 9),
              Row(
                children: [
                  Expanded(
                    child: Text(event.label, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppText.body(13.5, weight: FontWeight.w700, height: 1.2)),
                  ),
                  const SizedBox(width: 5),
                  Container(width: 7, height: 7, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
                ],
              ),
              const SizedBox(height: 3),
              Text('$start · $pct%', style: AppText.mono(11.5)),
            ],
          ),
        ),
      ),
    );
  }
}
