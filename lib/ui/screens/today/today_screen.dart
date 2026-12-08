import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../companion/advisors/advisor.dart';
import '../../../companion/insights/insight_engine.dart';
import '../../../companion/sessions/session_engine.dart';
import '../../../core/models/enums.dart';
import '../../../core/models/graph.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/time_utils.dart';
import '../../../pipeline/assembler.dart';
import '../../../providers/providers.dart';
import '../../actions.dart';
import '../../navigation.dart';
import '../../widgets/app_controls.dart';
import '../../widgets/chips.dart';
import '../advisors/session_screen.dart';
import '../more/journal_screen.dart';
import '../more/privacy_screen.dart';
import 'domain_card.dart';
import 'domain_screen.dart';
import 'day_picker.dart';
import '../app_shell.dart';

class TodayScreen extends ConsumerWidget {
  const TodayScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final graph = ref.watch(dayGraphProvider);
    final day = ref.watch(selectedDayProvider);
    final settings = ref.watch(settingsProvider);
    final bottom = MediaQuery.of(context).padding.bottom;
    final name = settings.displayName.trim();
    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        color: AppColors.ink,
        onRefresh: () async {
          await ref.read(ingestionProvider).runOnce();
          ref.read(dataVersionProvider.notifier).bump();
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(16, 10, 16, 110 + bottom),
          children: [
            _Header(name: name),
            const SizedBox(height: 10),
            _DayRow(day: day),
            const SizedBox(height: 12),
            graph.when(
              loading: () => const Padding(padding: EdgeInsets.only(top: 80), child: Center(child: CircularProgressIndicator(color: AppColors.ink))),
              error: (e, _) => const EmptyState(title: 'Could not load your day', message: 'Pull down to try again.', icon: Icons.error_outline_rounded),
              data: (g) => _Body(graph: g, day: day),
            ),
          ],
        ),
      ),
    );
  }
}

class _Header extends ConsumerWidget {
  const _Header({required this.name});
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final initial = name.isEmpty ? 'L' : name.substring(0, 1).toUpperCase();
    return Row(
      children: [
        Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: const BoxDecoration(color: AppColors.ink, shape: BoxShape.circle),
          child: Text(initial, style: AppText.display(18, color: AppColors.white)),
        ),
        const SizedBox(width: 12),
        Expanded(child: Text(name.isEmpty ? 'Hi there!' : 'Hi, $name!', style: AppText.body(20, weight: FontWeight.w700))),
        RoundIconButton(icon: Icons.search_rounded, color: Colors.transparent, tooltip: 'Ask', onTap: () => ref.read(tabProvider.notifier).go(Tabs.ask)),
        RoundIconButton(
          icon: Icons.tune_rounded,
          color: Colors.transparent,
          tooltip: 'Choose a day',
          onTap: () => showDayPicker(context),
        ),
      ],
    );
  }
}

class _DayRow extends ConsumerWidget {
  const _DayRow({required this.day});
  final DateTime day;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isToday = TimeUtils.sameDay(day, DateTime.now());
    return Row(
      children: [
        RoundIconButton(icon: Icons.chevron_left_rounded, size: 34, tooltip: 'Previous day', onTap: () => ref.read(selectedDayProvider.notifier).shift(-1)),
        Expanded(
          child: Text(
            isToday ? 'Today · ${TimeUtils.shortDay(day)}' : TimeUtils.longDay(day),
            textAlign: TextAlign.center,
            style: AppText.body(13.5, weight: FontWeight.w700, color: AppColors.body),
          ),
        ),
        RoundIconButton(icon: Icons.chevron_right_rounded, size: 34, tooltip: 'Next day', onTap: () => ref.read(selectedDayProvider.notifier).shift(1)),
      ],
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.graph, required this.day});
  final DayGraph graph;
  final DateTime day;

  List<LifeEvent> _shown() => [
        for (final e in graph.events)
          if (e.status != EventStatus.userRejected) e,
      ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final events = _shown();
    final anyData = ref.watch(hasDataProvider).value ?? false;
    if (events.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 40),
        child: EmptyState(
          title: anyData ? 'Nothing on this day' : 'Your day starts here',
          message: anyData
              ? 'No signals were recorded for ${TimeUtils.longDay(day)}.'
              : 'Connect a source to reconstruct your day on this device, or try the seeded demo day.',
          actions: [
            PillButton(label: 'Load demo day', icon: Icons.play_arrow_rounded, color: AppColors.coral, onTap: () => AppActions.loadDemo(ref)),
            PillButton(
              label: 'Connect sources',
              outlined: true,
              onTap: () => Nav.push<void>(context, const PrivacyScreen()),
            ),
          ],
        ),
      );
    }
    final nods = _nodItems(graph);
    final insightsAsync = ref.watch(insightsProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _DailyEdge(graph: graph, day: day, nodCount: nods.length),
        const SizedBox(height: 14),
        for (final d in LifeDomain.values) ...[
          _domainCard(context, ref, d, events),
          const SizedBox(height: 12),
        ],
        if (nods.isNotEmpty) ...[
          const SectionHeader('Needs your nod'),
          for (final n in nods) _NodCard(item: n, graph: graph),
        ],
        ...insightsAsync.when(
          data: (list) => list.isEmpty
              ? const <Widget>[]
              : [const SectionHeader('Patterns'), for (final i in list.take(3)) _InsightCard(insight: i)],
          loading: () => const <Widget>[],
          error: (_, __) => const <Widget>[],
        ),
      ],
    );
  }

  Widget _domainCard(BuildContext context, WidgetRef ref, LifeDomain d, List<LifeEvent> events) {
    final mine = [
      for (final e in events)
        if (LifeDomain.forKind(e.kind) == d) e,
    ];
    final sources = <String>{
      for (final e in mine)
        for (final l in graph.linksOf(e.id))
          if (graph.signals[l.signalId] != null && graph.signals[l.signalId]!.source != Sources.user) graph.signals[l.signalId]!.source,
    }.toList()
      ..sort();
    final count = mine.where((e) => e.kind != EventKind.visit).length;
    return DomainCard(
      domain: d,
      count: count,
      sources: sources,
      onTap: () => Navigator.of(context).push(PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 520),
        reverseTransitionDuration: const Duration(milliseconds: 420),
        pageBuilder: (_, __, ___) => DomainScreen(domain: d),
      )),
      onAdd: () => showAddNoteSheet(context, prefix: d.title),
    );
  }

  /// Things that need the person's decision: conflicts, inferences, and shaky events.
  List<_NodItem> _nodItems(DayGraph g) {
    final out = <_NodItem>[];
    for (final c in g.contradictions) {
      if (!c.isOpen) continue;
      final e = g.eventById(c.eventId);
      if (e != null) out.add(_NodItem.conflict(c, e));
    }
    for (final i in g.inferences) {
      if (i.status == 'inferred') {
        final e = g.eventById(i.eventId);
        if (e != null) out.add(_NodItem.inference(i, e));
      }
    }
    for (final e in g.events) {
      if (!EventKind.isStructural(e.kind) &&
          e.userState == null &&
          (e.status == EventStatus.observed || e.status == EventStatus.planned) &&
          e.confidence < 0.6) {
        out.add(_NodItem.shaky(e));
      }
    }
    return out.take(4).toList();
  }
}

class _NodItem {
  const _NodItem({required this.title, required this.subtitle, required this.event, this.inference, this.contradiction});
  final String title;
  final String subtitle;
  final LifeEvent event;
  final Inference? inference;
  final Contradiction? contradiction;

  factory _NodItem.conflict(Contradiction c, LifeEvent e) =>
      _NodItem(title: 'Your records disagree', subtitle: '${c.labelA}  vs  ${c.labelB}', event: e, contradiction: c);
  factory _NodItem.inference(Inference i, LifeEvent e) => _NodItem(title: i.statement, subtitle: 'Inferred, not observed. Is that right?', event: e, inference: i);
  factory _NodItem.shaky(LifeEvent e) => _NodItem(title: e.label, subtitle: 'Low confidence (${(e.confidence * 100).round()}%). Did this happen?', event: e);
}

class _NodCard extends ConsumerWidget {
  const _NodCard({required this.item, required this.graph});
  final _NodItem item;
  final DayGraph graph;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fb = ref.read(feedbackProvider);
    void done() => ref.read(dataVersionProvider.notifier).bump();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => Nav.openEvent(context, item.event.id),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(width: 8, height: 8, decoration: BoxDecoration(color: item.contradiction != null ? AppColors.amber : AppColors.blue, shape: BoxShape.circle)),
                    const SizedBox(width: 8),
                    Expanded(child: Text(item.title, style: AppText.body(14.5, weight: FontWeight.w700), maxLines: 2, overflow: TextOverflow.ellipsis)),
                  ],
                ),
                const SizedBox(height: 4),
                Text(item.subtitle, style: AppText.body(12.5, color: AppColors.body)),
                const SizedBox(height: 10),
                if (item.contradiction != null)
                  Row(children: [
                    Expanded(child: PillButton(label: 'Review', dense: true, onTap: () => Nav.openEvent(context, item.event.id))),
                  ])
                else
                  Row(children: [
                    PillButton(
                      label: 'Yes',
                      dense: true,
                      color: AppColors.teal,
                      onTap: () async {
                        if (item.inference != null) {
                          await fb.confirmInference(item.inference!);
                        } else {
                          await fb.confirmEvent(item.event);
                        }
                        done();
                      },
                    ),
                    const SizedBox(width: 8),
                    PillButton(
                      label: 'No',
                      dense: true,
                      outlined: true,
                      onTap: () async {
                        if (item.inference != null) {
                          await fb.rejectInference(item.inference!);
                        } else {
                          await fb.rejectEvent(item.event);
                        }
                        done();
                      },
                    ),
                  ]),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DailyEdge extends ConsumerWidget {
  const _DailyEdge({required this.graph, required this.day, required this.nodCount});
  final DayGraph graph;
  final DateTime day;
  final int nodCount;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final real = graph.events.where((e) => !EventKind.isStructural(e.kind) && e.status != EventStatus.userRejected && e.status != EventStatus.planned).toList();
    final lines = AdvisorEngine.briefing(AdvisorId.work, graph, day);
    final headline = real.isEmpty ? 'A quiet day' : '${real.length} moment${real.length == 1 ? '' : 's'}${nodCount > 0 ? ', $nodCount to check' : ''}';
    return Container(
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
      decoration: BoxDecoration(color: AppColors.black, borderRadius: BorderRadius.circular(28)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Container(width: 8, height: 8, decoration: const BoxDecoration(color: AppColors.coral, shape: BoxShape.circle)),
            const SizedBox(width: 8),
            Text('DAILY EDGE', style: AppText.label(11.5, color: AppColors.coral)),
          ]),
          const SizedBox(height: 10),
          Text(headline, style: AppText.display(26, color: AppColors.white, height: 1.1)),
          if (lines.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(lines.first.text, style: AppText.body(14, color: AppColors.white.withValues(alpha: 0.82), height: 1.4)),
          ],
          const SizedBox(height: 16),
          Wrap(spacing: 8, runSpacing: 8, children: [
            PillButton(
              label: 'Evening debrief',
              dense: true,
              color: AppColors.coral,
              foreground: AppColors.ink,
              onTap: () => Nav.push<void>(context, const SessionScreen(type: SessionType.eveningDebrief)),
            ),
            PillButton(
              label: 'Journal',
              dense: true,
              color: AppColors.white,
              foreground: AppColors.ink,
              onTap: () => Nav.push<void>(context, const JournalScreen()),
            ),
          ]),
        ],
      ),
    );
  }
}

class _InsightCard extends ConsumerWidget {
  const _InsightCard({required this.insight});
  final Insight insight;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => showAppSheet<void>(context, (ctx) => _InsightSheet(insight: insight)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 6, 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(color: AppColors.teal.withValues(alpha: 0.14), shape: BoxShape.circle),
                  child: const Icon(Icons.insights_rounded, size: 20, color: AppColors.teal),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(insight.title, style: AppText.body(14.5, weight: FontWeight.w700)),
                      const SizedBox(height: 3),
                      Text(insight.body, style: AppText.body(13, color: AppColors.body)),
                      const SizedBox(height: 6),
                      Text('${insight.advisor.shortName} · ${insight.supportingEventIds.length} events', style: AppText.mono(11.5)),
                    ],
                  ),
                ),
                RoundIconButton(
                  icon: Icons.close_rounded,
                  size: 32,
                  color: Colors.transparent,
                  iconColor: AppColors.mute,
                  tooltip: 'Hide for a week',
                  onTap: () async {
                    await ref.read(companionRepositoryProvider).setKv('insight.shown.${insight.id}', '${TimeUtils.nowEpoch()}');
                    ref.invalidate(insightsProvider);
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InsightSheet extends ConsumerWidget {
  const _InsightSheet({required this.insight});
  final Insight insight;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final graph = ref.watch(recentGraphProvider).value;
    final events = [
      if (graph != null)
        for (final id in insight.supportingEventIds)
          if (graph.eventById(id) != null) graph.eventById(id)!,
    ];
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
      children: [
        Text(insight.title, style: AppText.display(22)),
        const SizedBox(height: 8),
        Text(insight.body, style: AppText.body(14.5, color: AppColors.body)),
        const SectionHeader('Evidence'),
        for (final e in events)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(e.label, style: AppText.body(14, weight: FontWeight.w700)),
            subtitle: Text('${TimeUtils.shortDay(TimeUtils.toDate(e.tStart))} · ${TimeUtils.hhmm(e.tStart)}', style: AppText.mono(12)),
            trailing: ProvenanceChip(Assembler.provenanceOf(e.status), compact: true),
            onTap: () {
              Navigator.of(context).pop();
              Nav.openEvent(context, e.id);
            },
          ),
      ],
    );
  }
}
