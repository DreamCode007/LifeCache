import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/enums.dart';
import '../../../core/models/graph.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../providers/providers.dart';
import '../../navigation.dart';
import '../../widgets/app_controls.dart';
import '../../widgets/event_card.dart';
import '../more/journal_screen.dart';
import 'domain_card.dart';

/// The card expands to fill the screen (Hero), becomes the header, and a white sheet slides up
/// with a staggered two-column grid, as in the design video.
class DomainScreen extends ConsumerWidget {
  const DomainScreen({super.key, required this.domain});

  final LifeDomain domain;

  static const double _headerHeight = 150;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final graph = ref.watch(dayGraphProvider).value ?? DayGraph.empty;
    final color = AppColors.forDomain(domain);
    final route = ModalRoute.of(context);
    final anim = route?.animation ?? const AlwaysStoppedAnimation<double>(1);
    final top = MediaQuery.of(context).padding.top;
    final events = [
      for (final e in graph.events)
        if (LifeDomain.forKind(e.kind) == domain && e.status != EventStatus.userRejected) e,
    ];
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: Stack(
        children: [
          Positioned.fill(child: Hero(tag: 'domain_${domain.name}', child: DomainCard.fill(domain))),
          Positioned(
            left: 24,
            right: 12,
            top: top + 14,
            child: FadeTransition(
              opacity: CurvedAnimation(parent: anim, curve: const Interval(0.5, 1.0)),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  RoundIconButton(icon: Icons.arrow_back_rounded, color: Colors.transparent, iconColor: AppColors.white, tooltip: 'Back', onTap: () => Navigator.of(context).maybePop()),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(domain.title, style: AppText.display(30, color: AppColors.white)),
                        Text(domain.subtitle, style: AppText.body(14, color: AppColors.white.withValues(alpha: 0.85))),
                      ],
                    ),
                  ),
                  GestureDetector(
                    onTap: () => showAddNoteSheet(context, prefix: domain.title),
                    child: const Padding(padding: EdgeInsets.all(6), child: Icon(Icons.add_rounded, size: 40, color: AppColors.white)),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: top + _headerHeight,
            bottom: 0,
            child: SlideTransition(
              position: Tween<Offset>(begin: const Offset(0, 1), end: Offset.zero)
                  .animate(CurvedAnimation(parent: anim, curve: const Interval(0.35, 1.0, curve: Curves.easeOutCubic))),
              child: Container(
                decoration: const BoxDecoration(color: AppColors.sheet, borderRadius: BorderRadius.vertical(top: Radius.circular(30))),
                child: events.isEmpty
                    ? const EmptyState(title: 'Nothing here yet', message: 'Events in this category will appear as signals arrive.')
                    : _StaggeredGrid(events: events, color: color),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StaggeredGrid extends StatelessWidget {
  const _StaggeredGrid({required this.events, required this.color});
  final List<LifeEvent> events;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final left = <Widget>[];
    final right = <Widget>[];
    for (var i = 0; i < events.length; i++) {
      final e = events[i];
      // Alternating tall and short thumbnails give the grid its staggered rhythm.
      final tall = ((i ~/ 2) + i) % 2 == 0;
      final card = Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: EventCard(event: e, color: color, tall: tall, onTap: () => Nav.openEvent(context, e.id)),
      );
      (i.isEven ? left : right).add(card);
    }
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(14, 18, 14, 40 + MediaQuery.of(context).padding.bottom),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Column(children: left)),
          const SizedBox(width: 12),
          Expanded(child: Padding(padding: const EdgeInsets.only(top: 26), child: Column(children: right))),
        ],
      ),
    );
  }
}
