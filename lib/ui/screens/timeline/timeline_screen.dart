import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/models/enums.dart';
import '../../../core/models/graph.dart';
import '../../../core/models/timeline.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/time_utils.dart';
import '../../../pipeline/assembler.dart';
import '../../../providers/providers.dart';
import '../../navigation.dart';
import '../../widgets/app_controls.dart';
import '../../widgets/timeline_tile.dart';
import '../today/day_picker.dart';

class TimelineScreen extends ConsumerStatefulWidget {
  const TimelineScreen({super.key});

  @override
  ConsumerState<TimelineScreen> createState() => _TimelineScreenState();
}

class _TimelineScreenState extends ConsumerState<TimelineScreen> {
  bool _showLow = false;

  bool _visible(TimelineNode n) {
    if (_showLow) return true;
    if (n.provenance == Provenance.contested || n.provenance == Provenance.planned || n.provenance == Provenance.selfReported) return true;
    return n.confidence >= PipelineConstants.bandWeak;
  }

  @override
  Widget build(BuildContext context) {
    final graphAsync = ref.watch(dayGraphProvider);
    final day = ref.watch(selectedDayProvider);
    final days = ref.watch(daysWithEventsProvider).value ?? const <int>[];
    final bottom = MediaQuery.of(context).padding.bottom;
    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 12, 4),
            child: Row(
              children: [
                Expanded(child: Text('TIMELINE', style: AppText.display(28))),
                RoundIconButton(
                  icon: _showLow ? Icons.visibility_rounded : Icons.visibility_off_rounded,
                  color: Colors.transparent,
                  tooltip: _showLow ? 'Hide low-confidence items' : 'Show low-confidence items',
                  onTap: () => setState(() => _showLow = !_showLow),
                ),
                RoundIconButton(icon: Icons.calendar_month_rounded, color: Colors.transparent, tooltip: 'Choose a day', onTap: () => showDayPicker(context)),
              ],
            ),
          ),
          SizedBox(
            height: 62,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: days.isEmpty ? 1 : days.length.clamp(0, 30),
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, i) {
                final d = days.isEmpty ? TimeUtils.toEpoch(day) : days[i];
                final date = TimeUtils.toDate(d);
                final sel = TimeUtils.sameDay(date, day);
                return GestureDetector(
                  onTap: () => ref.read(selectedDayProvider.notifier).set(date),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: 56,
                    decoration: BoxDecoration(color: sel ? AppColors.ink : AppColors.white, borderRadius: BorderRadius.circular(18)),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(TimeUtils.weekdays[date.weekday - 1].substring(0, 3).toUpperCase(), style: AppText.label(10, color: sel ? AppColors.coral : AppColors.mute)),
                        const SizedBox(height: 3),
                        Text('${date.day}', style: AppText.display(20, color: sel ? AppColors.white : AppColors.ink)),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
            child: Wrap(
              spacing: 14,
              runSpacing: 4,
              children: [
                _legend(AppColors.ink, 'Observed', false),
                _legend(AppColors.blue, 'Inferred', true),
                _legend(AppColors.amber, 'Contested', false),
                _legend(AppColors.teal, 'Self-reported', false),
              ],
            ),
          ),
          Expanded(
            child: graphAsync.when(
              loading: () => const Center(child: CircularProgressIndicator(color: AppColors.ink)),
              error: (e, _) => const EmptyState(title: 'Could not load this day', message: 'Please try again.', icon: Icons.error_outline_rounded),
              data: (g) => _list(g, day, bottom),
            ),
          ),
        ],
      ),
    );
  }

  Widget _legend(Color color, String label, bool dashed) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 11,
            height: 11,
            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: color, width: 2.2)),
          ),
          const SizedBox(width: 5),
          Text(dashed ? '$label (dashed)' : label, style: AppText.body(11, color: AppColors.body, weight: FontWeight.w600)),
        ],
      );

  Widget _list(DayGraph g, DateTime day, double bottom) {
    final t0 = TimeUtils.toEpoch(TimeUtils.dayStart(day));
    final t1 = TimeUtils.toEpoch(TimeUtils.nextDay(day)) - 1;
    final window = Assembler.assembleWindow(g, t0, t1);
    final visibleNodes = [for (final n in window.nodes) if (_visible(n)) n];
    final filtered = AssembledWindow(start: window.start, end: window.end, nodes: visibleNodes, conflicts: window.conflicts);
    final items = Assembler.dayItems(filtered);
    final hidden = window.nodes.length - visibleNodes.length;
    if (items.isEmpty) {
      return const EmptyState(
        title: 'No timeline for this day',
        message: 'When signals arrive, the day is rebuilt here with confidence and provenance on every node.',
        icon: Icons.timeline_rounded,
      );
    }
    final visits = [for (final e in g.events) if (e.kind == EventKind.visit && e.status != EventStatus.userRejected) e];
    return ListView(
      padding: EdgeInsets.fromLTRB(16, 8, 16, 110 + bottom),
      children: [
        for (final v in visits)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Row(children: [
              const Icon(Icons.place_rounded, size: 16, color: AppColors.blue),
              const SizedBox(width: 6),
              Text('${v.label} · ${TimeUtils.hhmm(v.tStart)}–${TimeUtils.hhmm(v.tEnd)}', style: AppText.body(12.5, color: AppColors.body, weight: FontWeight.w700)),
            ]),
          ),
        for (var i = 0; i < items.length; i++)
          items[i].node != null
              ? TimelineRow(
                  node: items[i].node!,
                  first: i == 0,
                  last: i == items.length - 1,
                  onTap: () {
                    final id = items[i].node!.eventId;
                    if (id != null) Nav.openEvent(context, id);
                  },
                )
              : GapRow(gap: items[i].gap!),
        if (hidden > 0 && !_showLow)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('$hidden low-confidence item${hidden == 1 ? '' : 's'} hidden. Tap the eye to show them.', textAlign: TextAlign.center, style: AppText.body(12, color: AppColors.mute)),
          ),
      ],
    );
  }
}
