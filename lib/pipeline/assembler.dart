import '../core/constants/app_constants.dart';
import '../core/models/enums.dart';
import '../core/models/graph.dart';
import '../core/models/signal.dart';
import '../core/models/timeline.dart';
import '../core/utils/math_utils.dart';
import 'confidence_engine.dart';

/// Timeline assembly (architecture guide, section 13): nodes, 90 s merge and the UI contract.
abstract final class Assembler {
  static Provenance provenanceOf(String status) => switch (status) {
        EventStatus.planned => Provenance.planned,
        EventStatus.contested => Provenance.contested,
        EventStatus.userConfirmed => Provenance.selfReported,
        EventStatus.inferred => Provenance.inferred,
        _ => Provenance.observed,
      };

  static String? _evidenceLabel(Signal s) {
    if (s.source == Sources.photo && s.kind == 'exif') return 'Photo captured';
    if (s.source == Sources.screenshot) return 'Screenshot captured';
    if (s.source == Sources.message) return 'Message sent';
    return null;
  }

  /// Nodes for every event overlapping [t0, t1], plus evidence nodes and inference nodes.
  static AssembledWindow assembleWindow(DayGraph g, int t0, int t1) {
    final openSpatial = <String>{
      for (final c in g.contradictions)
        if (c.type == 'spatial' && c.isOpen && c.signalIdB != null) c.signalIdB!,
    };
    String? conflictForEvent(String eventId) {
      final open = [
        for (final c in g.contradictions)
          if (c.eventId == eventId && c.isOpen) c,
      ]..sort((a, b) => cmpChain([b.severity.compareTo(a.severity), a.id.compareTo(b.id)]));
      return open.isEmpty ? null : '${open.first.labelA} vs ${open.first.labelB}';
    }

    String? conflictForSignal(String signalId) {
      final hit = [
        for (final c in g.contradictions)
          if (c.isOpen && (c.signalIdA == signalId || c.signalIdB == signalId)) c,
      ]..sort((a, b) => cmpChain([b.severity.compareTo(a.severity), a.id.compareTo(b.id)]));
      return hit.isEmpty ? null : '${hit.first.labelA} vs ${hit.first.labelB}';
    }

    final nodes = <TimelineNode>[];
    final shown = [
      for (final e in g.events)
        if (e.kind != EventKind.visit && e.status != EventStatus.userRejected && intervalGap(e.tStart, e.tEnd, t0, t1) == 0) e,
    ];
    for (final e in shown) {
      final links = g.linksOf(e.id);
      final sources = <String>{
        for (final l in links)
          if (g.signals[l.signalId] != null) g.signals[l.signalId]!.source,
      }.toList()
        ..sort();
      nodes.add(TimelineNode(
        id: e.id,
        tEpoch: e.tStart,
        tEnd: e.tEnd > e.tStart ? e.tEnd : null,
        label: e.label,
        provenance: provenanceOf(e.status),
        confidence: e.confidence,
        kind: NodeKind.event,
        eventId: e.id,
        evidenceIds: [
          for (final l in links)
            if (l.role != LinkRole.weak) l.signalId,
        ],
        sources: sources,
        hasConflict: g.contradictionsOf(e.id).any((c) => c.isOpen),
        eventKind: e.kind,
        userConfirmed: e.status == EventStatus.userConfirmed,
        conflict: e.status == EventStatus.contested ? conflictForEvent(e.id) : null,
      ));
      for (final l in links) {
        final s = g.signals[l.signalId];
        final label = s == null ? null : _evidenceLabel(s);
        if (s == null || label == null || l.role == LinkRole.weak) continue;
        // Anchor signals already define the event node itself.
        if (l.role == LinkRole.anchor) continue;
        final contested = openSpatial.contains(s.id);
        nodes.add(TimelineNode(
          id: s.id,
          tEpoch: s.tStart,
          label: label,
          provenance: contested ? Provenance.contested : Provenance.observed,
          confidence: ConfidenceEngine.signalConfidence(s),
          kind: NodeKind.signal,
          eventId: e.id,
          evidenceIds: [s.id],
          sources: [s.source],
          hasConflict: contested,
          conflict: contested ? conflictForSignal(s.id) : null,
        ));
      }
    }
    final shownIds = {for (final e in shown) e.id};
    for (final i in g.inferences) {
      if (i.status == 'user_rejected') continue;
      final mid = i.midpoint;
      if (shownIds.contains(i.eventId) || (t0 <= mid && mid <= t1)) {
        nodes.add(TimelineNode(
          id: i.id,
          tEpoch: mid,
          tEnd: null,
          label: i.statement,
          provenance: i.status == 'user_confirmed' ? Provenance.selfReported : Provenance.inferred,
          confidence: i.confidence,
          kind: NodeKind.inference,
          eventId: i.eventId,
          evidenceIds: [...i.premiseSignalIds],
          rule: i.ruleId,
          premises: [...i.premiseSignalIds, ...i.premiseEventIds],
          userConfirmed: i.status == 'user_confirmed',
        ));
      }
    }
    nodes.sort((a, b) => cmpChain([a.tEpoch.compareTo(b.tEpoch), a.id.compareTo(b.id)]));
    final merged = <TimelineNode>[];
    for (final n in nodes) {
      final dup = merged.indexWhere((m) =>
          m.label == n.label && (m.tEpoch - n.tEpoch).abs() < PipelineConstants.nodeMergeWindowS && m.kind == n.kind);
      if (dup < 0) {
        merged.add(n);
      }
    }
    final conflicts = [
      for (final c in g.contradictions)
        if (shownIds.contains(c.eventId))
          ConflictSummary(id: c.id, type: c.type, summary: '${c.labelA} vs ${c.labelB}', open: c.isOpen, eventId: c.eventId),
    ];
    return AssembledWindow(start: t0, end: t1, nodes: merged, conflicts: conflicts);
  }

  /// Timeline rows for a day: nodes plus uncertainty gap bars where nothing is known.
  static List<TimelineItem> dayItems(AssembledWindow w) {
    final real = [
      for (final n in w.nodes)
        if (n.kind != NodeKind.inference) n,
    ];
    final infMids = [
      for (final n in w.nodes)
        if (n.kind == NodeKind.inference) n.tEpoch,
    ];
    final gaps = <GapBar>[];
    for (var i = 0; i < real.length - 1; i++) {
      final a = real[i];
      final b = real[i + 1];
      final start = a.tEnd ?? a.tEpoch;
      final end = b.tEpoch;
      if (end - start >= PipelineConstants.gapBarMinS && !infMids.any((m) => m >= start && m <= end)) {
        gaps.add(GapBar(start: start, end: end));
      }
    }
    final rows = <(int, int, TimelineItem)>[
      for (final n in w.nodes) (n.tEpoch, 0, TimelineItem.node(n)),
      for (final g in gaps) (g.start, 1, TimelineItem.gap(g)),
    ]..sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));
    return [for (final r in rows) r.$3];
  }

  /// "Why this confidence": the exact arithmetic for one event.
  static ConfidenceBreakdown explainEvent(DayGraph g, String eventId) {
    final linked = [
      for (final l in g.linksOf(eventId))
        if (g.signals[l.signalId] != null) g.signals[l.signalId]!,
    ];
    var maxSev = 0.0;
    for (final c in g.contradictionsOf(eventId)) {
      if (c.isOpen && c.severity > maxSev) maxSev = c.severity;
    }
    return ConfidenceEngine.explain(linked, maxSev);
  }
}
