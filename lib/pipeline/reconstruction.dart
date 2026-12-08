import '../core/constants/app_constants.dart';
import '../core/models/enums.dart';
import '../core/models/graph.dart';
import '../core/models/signal.dart';
import '../core/utils/geo_utils.dart';
import '../core/utils/time_utils.dart';
import 'aligner.dart';
import 'clusterer.dart';
import 'confidence_engine.dart';
import 'contradiction_manager.dart';
import 'draft.dart';
import 'inference_engine.dart';

/// Pipeline orchestration: align -> cluster -> contradict -> score -> infer -> publish.
///
/// The result is a pure function of the input signals. User feedback is itself a set of immutable
/// signals (source `user`), so corrections never edit history and survive re-runs because every
/// event, inference and contradiction id is deterministic.
abstract final class Reconstruction {
  static ReconstructionResult run(List<Signal> raw, {int? tzOffsetMin, int? nowEpoch}) {
    final now = nowEpoch ?? TimeUtils.nowEpoch();
    final feedback = [
      for (final s in raw)
        if (s.source == Sources.user && FeedbackKind.all.contains(s.kind)) s,
    ]..sort((a, b) => a.tStart != b.tStart ? a.tStart.compareTo(b.tStart) : a.id.compareTo(b.id));
    final data = [
      for (final s in raw)
        if (s.source != Sources.user) s,
    ];
    final aligned = TimeAligner.alignAll(data);
    final visits = Clusterer.detectVisits(aligned);
    final built = Clusterer.buildEvents(aligned, visits);
    final events = built.events;
    var contras = ContradictionManager.detect(aligned, events, visits, tzOffsetMin);

    final byId = <String, Signal>{for (final s in aligned) s.id: s, for (final s in feedback) s.id: s};
    final evById = {for (final e in events) e.id: e};

    final confirmed = <String>{};
    final rejected = <String>{};
    final lastAction = <String, String>{};
    final infFeedback = <String, String>{};

    for (final fb in feedback) {
      final p = fb.payload;
      switch (fb.kind) {
        case FeedbackKind.confirmEvent:
          final ev = evById['${p['event_id']}'];
          if (ev != null) {
            ev.links.add(LinkDraft(fb.id, LinkRole.support, 1.0));
            confirmed.add(ev.id);
            rejected.remove(ev.id);
            lastAction[ev.id] = 'confirmed';
          }
        case FeedbackKind.rejectEvent:
          final ev = evById['${p['event_id']}'];
          if (ev != null) {
            rejected.add(ev.id);
            confirmed.remove(ev.id);
            lastAction[ev.id] = 'dismissed';
          }
        case FeedbackKind.editLabel:
          final ev = evById['${p['event_id']}'];
          final label = p['label'];
          if (ev != null && label is String && label.trim().isNotEmpty) {
            ev.label = label.trim();
            lastAction.putIfAbsent(ev.id, () => 'edited');
          }
        case FeedbackKind.resolveContradiction:
          final cid = '${p['contradiction_id']}';
          final chosen = p['chosen'];
          final idx = contras.indexWhere((c) => c.id == cid);
          if (idx >= 0 && (chosen == 'a' || chosen == 'b')) {
            contras[idx] = contras[idx].copyWith(resolution: 'user_resolved', resolvedBy: 'user', note: 'chosen=$chosen');
            final ev = evById[contras[idx].eventId];
            if (ev != null) {
              ev.links.add(LinkDraft(fb.id, LinkRole.support, 1.0));
              lastAction[ev.id] = 'confirmed';
            }
          }
        case FeedbackKind.confirmInference:
        case FeedbackKind.rejectInference:
          infFeedback['${p['inference_id']}'] = fb.kind;
      }
    }

    for (final e in events) {
      final linked = [
        for (final l in e.links)
          if (byId.containsKey(l.signalId)) byId[l.signalId]!,
      ];
      var maxSev = 0.0;
      for (final c in contras) {
        if (c.eventId == e.id && c.isOpen && c.severity > maxSev) maxSev = c.severity;
      }
      e.confidence = double.parse(ConfidenceEngine.eventConfidence(linked, maxSev).toStringAsFixed(4));
      if (rejected.contains(e.id)) {
        e.status = EventStatus.userRejected;
      } else if (e.isPlanned && !confirmed.contains(e.id)) {
        e.status = EventStatus.planned;
      } else if (contras.any((c) => c.eventId == e.id && c.isOpen)) {
        e.status = EventStatus.contested;
      } else if (confirmed.contains(e.id)) {
        e.status = EventStatus.userConfirmed;
        e.isPlanned = false;
      } else {
        e.status = EventStatus.observed;
      }
      e.userState = lastAction[e.id];
    }

    final inferred = InferenceEngine.inferMissing(aligned, events, visits, tzOffsetMin);
    final infs = <Inference>[
      for (final i in inferred)
        switch (infFeedback[i.id]) {
          FeedbackKind.confirmInference => i.copyWith(
              status: 'user_confirmed',
              confidence: i.confidence > PipelineConstants.confirmedInferenceConfidence
                  ? i.confidence
                  : PipelineConstants.confirmedInferenceConfidence),
          FeedbackKind.rejectInference => i.copyWith(status: 'user_rejected'),
          _ => i,
        },
    ];

    final lifeEvents = <LifeEvent>[];
    final links = <EvidenceLink>[];
    for (final e in events) {
      lifeEvents.add(LifeEvent(
        id: e.id,
        label: e.label,
        kind: e.kind,
        tStart: e.tStart,
        tEnd: e.tEnd,
        confidence: e.confidence,
        status: e.status,
        placeId: (e.lat != null && e.lon != null) ? geohash(e.lat!, e.lon!) : null,
        userState: e.userState,
        parentId: e.parentId,
        updatedAt: now,
      ));
      final seen = <String>{};
      for (final l in e.links) {
        if (seen.add(l.signalId)) {
          links.add(EvidenceLink(eventId: e.id, signalId: l.signalId, role: l.role, weight: l.weight));
        }
      }
    }
    return ReconstructionResult(
      signals: [...aligned, ...feedback],
      events: lifeEvents,
      links: links,
      inferences: infs,
      contradictions: contras,
      unclustered: built.unclustered,
    );
  }
}
