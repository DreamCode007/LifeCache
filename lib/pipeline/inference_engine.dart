import '../core/constants/app_constants.dart';
import '../core/models/enums.dart';
import '../core/models/graph.dart';
import '../core/models/signal.dart';
import '../core/utils/geo_utils.dart';
import '../core/utils/hash_utils.dart';
import '../core/utils/math_utils.dart';
import '../core/utils/time_utils.dart';
import 'confidence_engine.dart';
import 'draft.dart';

/// Rule-based missing-event inference (architecture guide, section 11). The LLM never creates facts.
abstract final class InferenceEngine {
  static Inference? _make({
    required String rule,
    required String kind,
    required EventDraft event,
    required String statement,
    required List<String> premiseSigs,
    required List<String> premiseEvents,
    required Map<String, Signal> byId,
    required int t0,
    required int t1,
    double cap = PipelineConstants.inferenceCap,
  }) {
    // Hard constraint: an inference must cite at least one premise and a rule id.
    if (premiseSigs.isEmpty && premiseEvents.isEmpty) return null;
    final confs = [
      for (final i in premiseSigs)
        if (byId.containsKey(i)) ConfidenceEngine.signalConfidence(byId[i]!),
    ];
    final conf = ConfidenceEngine.inferenceConfidence(PipelineConstants.rulePriors[rule]!, confs, cap);
    final sortedSigs = [...premiseSigs]..sort();
    final sortedEvents = [...premiseEvents]..sort();
    return Inference(
      id: stableId('i', [rule, event.id, ...sortedSigs, ...sortedEvents]),
      eventId: event.id,
      kind: kind,
      statement: statement,
      ruleId: rule,
      premiseSignalIds: premiseSigs,
      premiseEventIds: premiseEvents,
      confidence: round4(conf),
      status: 'inferred',
      tStart: t0,
      tEnd: t1,
    );
  }

  static List<Inference> inferMissing(List<Signal> sigs, List<EventDraft> events, List<Visit> visits, int? tz) {
    final byId = {for (final s in sigs) s.id: s};
    final out = <Inference>[];

    // A. Gap fillers between consecutive observed events of a visit.
    for (final v in visits) {
      final seq = [
        for (final e in events)
          if (e.parentId == v.id && !e.isPlanned && e.status != EventStatus.userRejected) e,
      ]..sort((a, b) => cmpChain([a.tStart.compareTo(b.tStart), a.id.compareTo(b.id)]));
      for (var idx = 0; idx < seq.length - 1; idx++) {
        final a = seq[idx];
        final b = seq[idx + 1];
        final g0 = a.tEnd;
        final g1 = b.tStart;
        final gap = g1 - g0;
        if (gap < PipelineConstants.gapInferMinS) continue;
        Inference? made;
        // R-TRANSIT: calendar knows where the user is expected next, and it is a walkable move away.
        Signal? hint;
        for (var k = idx + 1; k < seq.length; k++) {
          final cal = byId[seq[k].calendarSignalId ?? ''];
          if (cal != null && cal.hasGeo) {
            hint = cal;
            break;
          }
        }
        if (hint != null) {
          final d = haversineM(v.lat, v.lon, hint.lat!, hint.lon!);
          if (d >= PipelineConstants.minTransitM &&
              d <= PipelineConstants.maxTransitM &&
              d / PipelineConstants.walkSpeedMps <= gap) {
            final name = hint.payloadString('location') ?? 'the next place';
            final startSig = a.anchorIds.isNotEmpty ? a.anchorIds.first : v.signalIds.first;
            made = _make(
              rule: 'R-TRANSIT', kind: 'gap_fill', event: b, statement: 'Likely walked to $name',
              premiseSigs: [startSig, hint.id], premiseEvents: [a.id, b.id], byId: byId, t0: g0, t1: g1,
            );
          }
        }
        // R-SETUP: arrival, then an app or document opens 15-45 minutes later at the same place.
        if (made == null &&
            a.kind == EventKind.arrival &&
            (b.kind == EventKind.workSession || b.kind == EventKind.share) &&
            gap >= PipelineConstants.setupMinS &&
            gap <= PipelineConstants.setupMaxS) {
          final startSig = a.anchorIds.isNotEmpty ? a.anchorIds.first : v.signalIds.first;
          made = _make(
            rule: 'R-SETUP', kind: 'gap_fill', event: b, statement: "Likely set up and prepared before '${b.label}'",
            premiseSigs: [startSig, b.anchorIds.first], premiseEvents: [a.id, b.id], byId: byId, t0: g0, t1: g1,
          );
        }
        // R-IDLE: long stretch with no signals while stationary. Labelled unknown, never guessed.
        if (made == null && gap >= PipelineConstants.idleMinS) {
          made = _make(
            rule: 'R-IDLE', kind: 'gap_fill', event: b,
            statement: 'Stationary at ${v.placeName ?? 'this place'}, activity unknown',
            premiseSigs: [v.signalIds.first], premiseEvents: [a.id, b.id], byId: byId, t0: g0, t1: g1,
          );
        }
        if (made != null) out.add(made);
      }
    }

    // B. Expected-but-absent: a calendar entry with no corroborating evidence.
    for (final e in events) {
      if (!e.isPlanned || e.calendarSignalId == null) continue;
      final inf = _make(
        rule: 'R-PLANNED', kind: 'unattended_intent', event: e,
        statement: 'Planned: ${e.label}, but there is no evidence it happened',
        premiseSigs: [e.calendarSignalId!], premiseEvents: const [], byId: byId, t0: e.tStart, t1: e.tEnd,
        cap: PipelineConstants.plannedCap,
      );
      if (inf != null) out.add(inf);
    }

    // C. Causal sequence: a document shared after a calendar event that has no observed end.
    for (final share in events.where((e) => e.kind == EventKind.share)) {
      for (final e in events) {
        if (EventKind.isStructural(e.kind) || e.isPlanned || e.calendarSignalId == null || e.id == share.id) continue;
        final anchors = [
          for (final i in e.anchorIds)
            if (byId.containsKey(i)) byId[i]!,
        ];
        final onlyApps = anchors.isNotEmpty && anchors.every((a) => a.kind == 'app_session');
        final d = share.tStart - e.tEnd;
        if (onlyApps && d >= 0 && d <= 3600) {
          final inf = _make(
            rule: 'R-SEQUENCE', kind: 'causal_sequence', event: e,
            statement: "'${e.label}' likely concluded before ${TimeUtils.hhmm(share.tStart, tz)}",
            premiseSigs: [e.anchorIds.first, share.anchorIds.first], premiseEvents: [e.id, share.id],
            byId: byId, t0: e.tEnd, t1: share.tStart,
          );
          if (inf != null) out.add(inf);
          break;
        }
      }
    }

    // Inferences may never chain: premises are signals/events only (guaranteed above).
    final unique = <String, Inference>{for (final i in out) i.id: i};
    final res = unique.values.toList()..sort((a, b) => cmpChain([a.tStart.compareTo(b.tStart), a.id.compareTo(b.id)]));
    return res;
  }
}
