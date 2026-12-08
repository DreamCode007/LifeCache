import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/enums.dart';
import '../../../core/models/graph.dart';
import '../../../core/models/signal.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/time_utils.dart';
import '../../../data/fastapi_client.dart';
import '../../../pipeline/assembler.dart';
import '../../../pipeline/confidence_engine.dart';
import '../../../providers/providers.dart';
import '../../navigation.dart';
import '../../widgets/app_controls.dart';
import '../../widgets/chips.dart';
import '../../widgets/confidence_ring.dart';
import '../../widgets/place_panel.dart';
import '../../widgets/signal_labels.dart';
import '../more/journal_screen.dart';

/// Everything known about one event: evidence, conflicts, inferences and the confidence maths.
class EventDetailScreen extends ConsumerStatefulWidget {
  const EventDetailScreen({super.key, required this.eventId});

  final String eventId;

  @override
  ConsumerState<EventDetailScreen> createState() => _EventDetailScreenState();
}

class _EventDetailScreenState extends ConsumerState<EventDetailScreen> {
  DayGraph? _graph;
  LifeEvent? _event;
  bool _loading = true;
  bool _missing = false;
  bool _showMath = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = ref.read(graphRepositoryProvider);
    final e = await repo.eventById(widget.eventId);
    if (!mounted) return;
    if (e == null) {
      setState(() {
        _missing = true;
        _loading = false;
      });
      return;
    }
    final g = await repo.loadAround(e);
    if (!mounted) return;
    setState(() {
      _event = g.eventById(e.id) ?? e;
      _graph = g;
      _loading = false;
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      ref.read(dataVersionProvider.notifier).bump();
      await _load();
    } on Object {
      if (mounted) showToast(context, 'That did not work. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Color get _color => AppColors.forDomain(LifeDomain.forKind(_event?.kind ?? EventKind.workSession));

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(backgroundColor: AppColors.canvas, body: Center(child: CircularProgressIndicator(color: AppColors.ink)));
    }
    final e = _event;
    final g = _graph;
    if (_missing || e == null || g == null) {
      return Scaffold(
        backgroundColor: AppColors.canvas,
        appBar: AppBar(backgroundColor: Colors.transparent, elevation: 0),
        body: const EmptyState(title: 'This moment is gone', message: 'It may have been forgotten or rebuilt.', icon: Icons.history_toggle_off_rounded),
      );
    }
    final prov = Assembler.provenanceOf(e.status);
    final top = MediaQuery.of(context).padding.top;
    final bottom = MediaQuery.of(context).padding.bottom;
    final band = ConfidenceEngine.band(e.confidence);
    final span = e.tEnd > e.tStart ? '${TimeUtils.hhmm(e.tStart)}–${TimeUtils.hhmm(e.tEnd)} · ${TimeUtils.duration(e.tEnd - e.tStart)}' : TimeUtils.hhmm(e.tStart);
    return Scaffold(
      backgroundColor: _color,
      body: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(12, top + 8, 12, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    RoundIconButton(icon: Icons.arrow_back_rounded, color: Colors.transparent, iconColor: AppColors.white, tooltip: 'Back', onTap: () => Navigator.of(context).maybePop()),
                    const Spacer(),
                    PopupMenuButton<String>(
                      icon: const Icon(Icons.more_horiz_rounded, color: AppColors.white),
                      color: AppColors.white,
                      onSelected: (v) {
                        if (v == 'rename') _rename(e);
                        if (v == 'forget') _forget(e);
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'rename', child: Text('Rename')),
                        PopupMenuItem(value: 'forget', child: Text('Forget this moment')),
                      ],
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(e.label.toUpperCase(), style: AppText.display(26, color: AppColors.white), maxLines: 3, overflow: TextOverflow.ellipsis),
                            const SizedBox(height: 6),
                            Text('${TimeUtils.shortDay(TimeUtils.toDate(e.tStart))} · $span', style: AppText.body(13.5, color: AppColors.white.withValues(alpha: 0.9))),
                            const SizedBox(height: 10),
                            Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(color: AppColors.white, borderRadius: BorderRadius.circular(20)),
                                child: Text(prov.label, style: AppText.body(11.5, weight: FontWeight.w800, color: AppColors.forProvenance(prov), height: 1.1)),
                              ),
                              Text('${band.label} confidence', style: AppText.body(12.5, weight: FontWeight.w700, color: AppColors.white)),
                            ]),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: const BoxDecoration(color: AppColors.white, shape: BoxShape.circle),
                        child: ConfidenceRing(
                          value: e.confidence,
                          color: AppColors.forProvenance(prov == Provenance.observed ? Provenance.selfReported : prov),
                          size: 64,
                          stroke: 6,
                          dashed: prov == Provenance.inferred,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Container(
              width: double.infinity,
              decoration: const BoxDecoration(color: AppColors.sheet, borderRadius: BorderRadius.vertical(top: Radius.circular(30))),
              child: ListView(
                padding: EdgeInsets.fromLTRB(18, 20, 18, 40 + bottom),
                children: _sections(e, g),
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _sections(LifeEvent e, DayGraph g) {
    final out = <Widget>[];
    out.add(_actions(e));
    final contras = g.contradictionsOf(e.id);
    if (contras.isNotEmpty) {
      out.add(const SectionHeader('Conflicts'));
      for (final c in contras) {
        out.add(_conflictCard(e, c));
      }
    }
    final infs = g.inferencesOf(e.id).where((i) => i.status != 'user_rejected').toList();
    if (infs.isNotEmpty) {
      out.add(const SectionHeader('Inferred, not observed'));
      for (final i in infs) {
        out.add(_inferenceCard(g, i));
      }
    }
    final points = _placePoints(g, e);
    if (points.length >= 2 || (points.length == 1)) {
      out.add(const SectionHeader('Where'));
      out.add(PlacePanel(points: points));
    }
    final links = [...g.linksOf(e.id)]..sort((a, b) {
        const order = {'anchor': 0, 'support': 1, 'context': 2, 'weak': 3};
        final c = (order[a.role] ?? 4).compareTo(order[b.role] ?? 4);
        return c != 0 ? c : a.signalId.compareTo(b.signalId);
      });
    if (links.isNotEmpty) {
      out.add(SectionHeader('Evidence (${links.length})'));
      for (final l in links) {
        final s = g.signals[l.signalId];
        if (s != null) out.add(_evidenceTile(l, s));
      }
    }
    final children = [
      for (final c in g.events)
        if (c.parentId == e.id && c.status != EventStatus.userRejected) c,
    ]..sort((a, b) => a.tStart.compareTo(b.tStart));
    if (children.isNotEmpty) {
      out.add(const SectionHeader('Inside this visit'));
      for (final c in children) {
        out.add(ListTile(
          contentPadding: EdgeInsets.zero,
          leading: ConfidenceRing(value: c.confidence, color: AppColors.forProvenance(Assembler.provenanceOf(c.status)), size: 36, stroke: 3.5),
          title: Text(c.label, style: AppText.body(14, weight: FontWeight.w700)),
          subtitle: Text(TimeUtils.hhmm(c.tStart), style: AppText.mono(12)),
          onTap: () => Nav.openEvent(context, c.id),
        ));
      }
    }
    out.add(const SectionHeader('How this number was computed'));
    out.add(_math(g, e));
    return out;
  }

  // ------------------------------------------------------------------ actions

  Widget _actions(LifeEvent e) {
    final fb = ref.read(feedbackProvider);
    final confirmed = e.status == EventStatus.userConfirmed;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (!confirmed)
          PillButton(label: e.status == EventStatus.planned ? 'Yes, it happened' : 'Yes, this happened', icon: Icons.check_rounded, color: AppColors.teal, dense: true, busy: _busy, onTap: () => _run(() => fb.confirmEvent(e))),
        PillButton(
          label: 'Not right',
          icon: Icons.close_rounded,
          outlined: true,
          dense: true,
          onTap: () => _run(() async {
            await fb.rejectEvent(e);
            if (mounted) Navigator.of(context).maybePop();
          }),
        ),
        PillButton(label: 'Add a note', icon: Icons.edit_note_rounded, outlined: true, dense: true, onTap: () => showAddNoteSheet(context, event: e).then((_) => _load())),
      ],
    );
  }

  Future<void> _rename(LifeEvent e) async {
    final c = TextEditingController(text: e.label);
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.sheet,
        title: Text('Rename', style: AppText.display(20)),
        content: AppTextField(controller: c, hint: 'What would you call it?', autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.of(ctx).pop(c.text), child: const Text('Save')),
        ],
      ),
    );
    c.dispose();
    if (value != null && value.trim().isNotEmpty && mounted) {
      await _run(() => ref.read(feedbackProvider).editLabel(e, value.trim()));
    }
  }

  Future<void> _forget(LifeEvent e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.sheet,
        title: Text('Forget this moment?', style: AppText.display(20)),
        content: Text(
          'The evidence behind it is deleted from this device and will not come back on the next scan. This cannot be undone.',
          style: AppText.body(14, color: AppColors.body),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Keep')),
          TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Forget', style: TextStyle(color: AppColors.danger))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _run(() async {
      final days = await ref.read(graphRepositoryProvider).forgetEvent(e.id);
      await ref.read(pipelineProvider).rebuildDays(days);
      final api = ref.read(apiClientProvider);
      if (api != null) {
        try {
          await api.forget(eventIds: [e.id]);
        } on ApiException {
          // The local deletion already happened; the cloud copy can be wiped from Privacy.
        }
      }
    });
    if (mounted) Navigator.of(context).maybePop();
  }

  // ---------------------------------------------------------------- conflicts

  Widget _conflictCard(LifeEvent e, Contradiction c) {
    final open = c.isOpen;
    final fb = ref.read(feedbackProvider);
    final typeName = switch (c.type) {
      'temporal' => 'Timing disagrees',
      'spatial' => 'Place disagrees',
      'existence' => 'Did it happen?',
      'attribution' => 'Account disagrees',
      _ => 'Order disagrees',
    };
    final chosen = c.chosen;
    Widget claim(String label, double conf, String side, String signalId) {
      final isChosen = chosen == side;
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isChosen ? AppColors.teal.withValues(alpha: 0.10) : AppColors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: isChosen ? AppColors.teal : AppColors.line, width: 1.2),
        ),
        child: Row(
          children: [
            Expanded(child: Text(label, style: AppText.body(13.5, weight: FontWeight.w700))),
            const SizedBox(width: 8),
            Text('${(conf * 100).round()}%', style: AppText.mono(12)),
            if (isChosen) const Padding(padding: EdgeInsets.only(left: 6), child: Icon(Icons.check_circle_rounded, size: 18, color: AppColors.teal)),
          ],
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: open ? AppColors.amber.withValues(alpha: 0.08) : AppColors.tile,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: open ? AppColors.amber : Colors.transparent, width: 1.4),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(open ? Icons.priority_high_rounded : Icons.verified_rounded, size: 18, color: open ? AppColors.amber : AppColors.teal),
            const SizedBox(width: 6),
            Expanded(child: Text(typeName, style: AppText.body(14.5, weight: FontWeight.w800))),
            Text('severity ${(c.severity * 100).round()}%', style: AppText.mono(11.5)),
          ]),
          const SizedBox(height: 10),
          claim(c.labelA, c.confidenceA, 'a', c.signalIdA ?? ''),
          const SizedBox(height: 8),
          claim(c.labelB, c.confidenceB, 'b', c.signalIdB ?? ''),
          const SizedBox(height: 10),
          Text(c.resolution == 'user_resolved' ? 'You settled this.' : c.note, style: AppText.body(12.5, color: AppColors.body)),
          if (open) ...[
            const SizedBox(height: 12),
            Text('Which is right?', style: AppText.label(11)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              PillButton(label: _short(c.labelA), dense: true, busy: _busy, onTap: () => _run(() => fb.resolveContradiction(c, 'a', e.tStart))),
              PillButton(label: _short(c.labelB), dense: true, outlined: true, onTap: () => _run(() => fb.resolveContradiction(c, 'b', e.tStart))),
            ]),
          ],
        ],
      ),
    );
  }

  String _short(String s) => s.length > 30 ? '${s.substring(0, 28)}…' : s;

  // --------------------------------------------------------------- inferences

  Widget _inferenceCard(DayGraph g, Inference i) {
    final fb = ref.read(feedbackProvider);
    final confirmed = i.status == 'user_confirmed';
    final premises = [
      for (final id in i.premiseSignalIds)
        if (g.signals[id] != null) signalTitle(g.signals[id]!),
    ];
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: AppColors.blue.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(20)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ConfidenceRing(value: i.confidence, color: confirmed ? AppColors.teal : AppColors.blue, size: 42, dashed: !confirmed, stroke: 4),
              const SizedBox(width: 12),
              Expanded(child: Text(i.statement, style: AppText.body(15, weight: FontWeight.w800, height: 1.25))),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(spacing: 6, runSpacing: 6, children: [
            ProvenanceChip(confirmed ? Provenance.selfReported : Provenance.inferred, compact: true),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(color: AppColors.blue.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(8)),
              child: Text(i.ruleId, style: AppText.mono(10.5, color: AppColors.blue)),
            ),
            Text('${TimeUtils.hhmm(i.tStart)}–${TimeUtils.hhmm(i.tEnd)}', style: AppText.mono(11.5)),
          ]),
          const SizedBox(height: 8),
          Text('Based on: ${premises.isEmpty ? 'recorded events' : premises.join(' and ')}.', style: AppText.body(12.5, color: AppColors.body)),
          if (!confirmed) ...[
            const SizedBox(height: 12),
            Row(children: [
              PillButton(label: 'That is right', dense: true, color: AppColors.teal, busy: _busy, onTap: () => _run(() => fb.confirmInference(i))),
              const SizedBox(width: 8),
              PillButton(label: 'Not right', dense: true, outlined: true, onTap: () => _run(() => fb.rejectInference(i))),
            ]),
          ],
        ],
      ),
    );
  }

  // ----------------------------------------------------------------- evidence

  Widget _evidenceTile(EvidenceLink l, Signal s) {
    final detail = signalDetail(s);
    final conf = ConfidenceEngine.signalConfidence(s);
    final roleColor = switch (l.role) {
      'anchor' => AppColors.ink,
      'support' => AppColors.teal,
      'context' => AppColors.blue,
      _ => AppColors.mute,
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: AppColors.tile,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => showAppSheet<void>(context, (ctx) => _SignalSheet(signal: s)),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                SourceDot(s.source, size: 36, background: AppColors.white),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(signalTitle(s), style: AppText.body(13.5, weight: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis),
                      if (detail.isNotEmpty) Text(detail, style: AppText.body(12, color: AppColors.body), maxLines: 2, overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 3),
                      Text('${signalTime(s)} · ${sigmaLabel(s.tSigmaS)}', style: AppText.mono(11.5)),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(l.role.toUpperCase(), style: AppText.label(9, color: roleColor)),
                    const SizedBox(height: 4),
                    Text('${(conf * 100).round()}%', style: AppText.mono(12, color: AppColors.ink)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<PlacePoint> _placePoints(DayGraph g, LifeEvent e) {
    final pts = <PlacePoint>[];
    final seen = <String>{};
    final ids = <String>[
      for (final l in g.linksOf(e.id)) l.signalId,
      if (e.parentId != null)
        for (final l in g.linksOf(e.parentId!)) l.signalId,
    ];
    for (final id in ids) {
      if (!seen.add(id)) continue;
      final s = g.signals[id];
      if (s == null || !s.hasGeo) continue;
      final label = switch (s.source) {
        Sources.location => s.payloadString('place_name') ?? 'Trace',
        Sources.photo => 'Photo GPS',
        Sources.calendar => s.payloadString('location') ?? 'Calendar',
        _ => Sources.label(s.source),
      };
      final color = switch (s.source) {
        Sources.location => AppColors.blue,
        Sources.photo => AppColors.coral,
        Sources.calendar => AppColors.teal,
        _ => AppColors.ink,
      };
      pts.add(PlacePoint(label: label, lat: s.lat!, lon: s.lon!, sigmaM: s.locSigmaM ?? 30, color: color));
    }
    return pts.take(4).toList();
  }

  // --------------------------------------------------------------------- math

  Widget _math(DayGraph g, LifeEvent e) {
    final b = Assembler.explainEvent(g, e.id);
    Widget cell(String t, {bool head = false, int flex = 1, bool right = true}) => Expanded(
          flex: flex,
          child: Text(t, textAlign: right ? TextAlign.right : TextAlign.left, style: head ? AppText.label(9.5) : AppText.mono(11.5, color: AppColors.ink)),
        );
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: AppColors.tile, borderRadius: BorderRadius.circular(20)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: () => setState(() => _showMath = !_showMath),
            behavior: HitTestBehavior.opaque,
            child: Row(children: [
              Expanded(
                child: Text(
                  'Each signal adds evidence; independent sources count fully, repeats count 0.3×; open conflicts lower the result.',
                  style: AppText.body(12.5, color: AppColors.body),
                ),
              ),
              Icon(_showMath ? Icons.expand_less_rounded : Icons.expand_more_rounded),
            ]),
          ),
          if (_showMath) ...[
            const SizedBox(height: 12),
            Row(children: [
              cell('SIGNAL', head: true, flex: 3, right: false),
              cell('r', head: true),
              cell('time', head: true),
              cell('geo', head: true),
              cell('c', head: true),
              cell('d', head: true),
            ]),
            const Divider(height: 14),
            for (final r in b.rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(children: [
                  cell(r.signalId.length > 11 ? '${r.signalId.substring(0, 11)}…' : r.signalId, flex: 3, right: false),
                  cell(r.reliability.toStringAsFixed(2)),
                  cell(r.pTime.toStringAsFixed(2)),
                  cell(r.pGeo.toStringAsFixed(2)),
                  cell(r.confidence.toStringAsFixed(2)),
                  cell(r.diversity.toStringAsFixed(1)),
                ]),
              ),
            const Divider(height: 18),
            _line('Combined (noisy-OR)', b.noisyOr.toStringAsFixed(3)),
            _line('Conflict penalty', '×${b.penalty.toStringAsFixed(3)}  (worst open severity ${b.maxSeverity.toStringAsFixed(2)})'),
            _line('Final', '${b.finalConfidence.toStringAsFixed(3)}  ·  ${b.band.label}', bold: true),
          ],
        ],
      ),
    );
  }

  Widget _line(String k, String v, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Expanded(child: Text(k, style: AppText.body(12.5, color: AppColors.body))),
          Text(v, style: AppText.mono(12.5, color: AppColors.ink).copyWith(fontWeight: bold ? FontWeight.w800 : FontWeight.w500)),
        ]),
      );
}

class _SignalSheet extends StatelessWidget {
  const _SignalSheet({required this.signal});
  final Signal signal;

  @override
  Widget build(BuildContext context) {
    final s = signal;
    final rows = <(String, String)>[
      ('Source', Sources.label(s.source)),
      ('Kind', s.kind),
      ('When', '${TimeUtils.shortDay(TimeUtils.toDate(s.tStart))} ${signalTime(s)}'),
      ('Time uncertainty', sigmaLabel(s.tSigmaS)),
      if (s.hasGeo) ('Place', '${s.lat!.toStringAsFixed(5)}, ${s.lon!.toStringAsFixed(5)}'),
      if (s.locSigmaM != null) ('Place accuracy', '±${s.locSigmaM!.round()} m'),
      ('Reliability', ConfidenceEngine.sourceReliability(s.source, s.kind).toStringAsFixed(2)),
      ('Signal confidence', ConfidenceEngine.signalConfidence(s).toStringAsFixed(2)),
      ('ID', s.id),
    ];
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
      children: [
        Row(children: [
          SourceDot(s.source, size: 40, background: AppColors.tile),
          const SizedBox(width: 12),
          Expanded(child: Text(signalTitle(s), style: AppText.display(20))),
        ]),
        if (s.text.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(s.text, style: AppText.body(14, color: AppColors.body)),
        ],
        const SizedBox(height: 14),
        for (final r in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 130, child: Text(r.$1, style: AppText.body(12.5, color: AppColors.mute, weight: FontWeight.w600))),
              Expanded(child: Text(r.$2, style: AppText.mono(12.5, color: AppColors.ink))),
            ]),
          ),
      ],
    );
  }
}
