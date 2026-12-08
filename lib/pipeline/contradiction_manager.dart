import 'dart:math' as math;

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

/// Contradiction detection and the four-step resolution policy (architecture guide, section 12).
abstract final class ContradictionManager {
  static const Map<String, String> _sourceNames = {
    'calendar': 'Calendar',
    'audio': 'Audio',
    'usage': 'App usage',
    'photo': 'Photo',
    'message': 'Message',
    'document': 'Document',
    'location': 'Location trace',
    'screenshot': 'Screenshot',
  };

  static String sourceName(Signal s) {
    if (s.source == 'photo' && s.kind == 'mtime') return 'File modified time';
    if (s.source == 'photo' && s.kind == 'exif') return 'Photo EXIF';
    return _sourceNames[s.source] ?? s.source;
  }

  static ({double lat, double lon, double sigma, String signalId, String place})? _traceAt(
      int t, List<Visit> visits, List<Signal> sigs) {
    for (final v in visits) {
      if (v.tStart - v.sigmaT <= t && t <= v.tEnd + v.sigmaT) {
        return (lat: v.lat, lon: v.lon, sigma: v.locSigmaM, signalId: v.signalIds.first, place: v.placeName ?? '');
      }
    }
    Signal? best;
    for (final f in sigs) {
      if (f.source == Sources.location && f.kind == 'gps_fix' && f.hasGeo && (f.tStart - t).abs() <= 600) {
        if (best == null || (f.tStart - t).abs() < (best.tStart - t).abs()) best = f;
      }
    }
    if (best != null) {
      return (lat: best.lat!, lon: best.lon!, sigma: best.locSigmaM ?? 50.0, signalId: best.id, place: '');
    }
    return null;
  }

  static Map<String, Object?> _claim(String label, Signal s, double confidence, Object? value) => {
        'label': label,
        'signal_id': s.id,
        'source': s.source,
        'confidence': round4(confidence),
        'value': value,
      };

  /// Resolution policy: reliability ratio -> known failure modes -> keep both.
  static Contradiction _build({
    required String id,
    required String eventId,
    required String type,
    required Map<String, Object?> claimA,
    required Map<String, Object?> claimB,
    required double severity,
    required String hint,
  }) {
    final a = claimA['confidence']! as double;
    final b = claimB['confidence']! as double;
    String resolution;
    String? resolvedBy;
    String note;
    if (a >= 2.0 * b) {
      resolution = 'prefer_a';
      resolvedBy = 'rule';
      note = "Reliability-weighted: '${claimA['label']}' is at least 2x more reliable, so it wins. The other claim is kept as rejected.";
    } else if (b >= 2.0 * a) {
      resolution = 'prefer_b';
      resolvedBy = 'rule';
      note = "Reliability-weighted: '${claimB['label']}' is at least 2x more reliable, so it wins. The other claim is kept as rejected.";
    } else {
      resolution = 'kept_both';
      resolvedBy = null;
      note = hint.isNotEmpty ? hint : 'Neither claim is reliable enough to win, so both are kept.';
    }
    return Contradiction(
      id: id,
      eventId: eventId,
      type: type,
      claimA: claimA,
      claimB: claimB,
      severity: severity,
      resolution: resolution,
      resolvedBy: resolvedBy,
      note: note,
    );
  }

  static List<Contradiction> detect(List<Signal> sigs, List<EventDraft> events, List<Visit> visits, int? tz) {
    final byId = {for (final s in sigs) s.id: s};
    final out = <Contradiction>[];
    String hhmm(int t) => TimeUtils.hhmm(t, tz);

    // 1. Temporal: calendar plan vs observed anchor start.
    for (final e in events) {
      if (e.calendarSignalId == null || e.isPlanned || EventKind.isStructural(e.kind)) continue;
      final cal = byId[e.calendarSignalId];
      final anchors = [
        for (final i in e.anchorIds)
          if (byId.containsKey(i)) byId[i]!,
      ]..sort((a, b) => cmpChain([a.tStart.compareTo(b.tStart), a.id.compareTo(b.id)]));
      if (cal == null || anchors.isEmpty) continue;
      final first = anchors.first;
      final diff = (cal.tStart - first.tStart).abs().toDouble();
      final combined = math.sqrt(cal.tSigmaS * cal.tSigmaS + first.tSigmaS * first.tSigmaS);
      if (diff > combined) {
        out.add(_build(
          id: stableId('c', ['temporal', cal.id, first.id]),
          eventId: e.id,
          type: 'temporal',
          claimA: _claim('Calendar: starts ${hhmm(cal.tStart)}', cal, ConfidenceEngine.timeClaimConfidence(cal), cal.tStart),
          claimB: _claim('${sourceName(first)}: starts ${hhmm(first.tStart)}', first, ConfidenceEngine.timeClaimConfidence(first), first.tStart),
          severity: round4(clampD(diff / (diff + 900.0), 0.0, 1.0)),
          hint: 'Calendar times are intent, not fact: the observed start can legitimately differ from the plan.',
        ));
      }
    }

    // 2. Temporal: two timestamps of the same real-world item (payload.refers_to).
    final evOf = <String, String>{};
    for (final e in events) {
      for (final l in e.links) {
        evOf.putIfAbsent(l.signalId, () => e.id);
      }
    }
    final byIdSorted = [...sigs]..sort((a, b) => a.id.compareTo(b.id));
    for (final s in byIdSorted) {
      final refId = s.payload['refers_to'];
      final ref = refId is String ? byId[refId] : null;
      if (ref == null) continue;
      final Signal reference;
      final Signal other;
      if (ref.tSigmaS <= s.tSigmaS) {
        reference = ref;
        other = s;
      } else {
        reference = s;
        other = ref;
      }
      final diff = (other.tStart - reference.tStart).abs().toDouble();
      if (diff > 2.0 * reference.tSigmaS + 60.0) {
        final eventId = evOf[reference.id] ?? evOf[other.id];
        if (eventId == null) continue;
        out.add(_build(
          id: stableId('c', ['temporal', reference.id, other.id]),
          eventId: eventId,
          type: 'temporal',
          claimA: _claim('${sourceName(reference)}: ${hhmm(reference.tStart)}', reference, ConfidenceEngine.timeClaimConfidence(reference), reference.tStart),
          claimB: _claim('${sourceName(other)}: ${hhmm(other.tStart)}', other, ConfidenceEngine.timeClaimConfidence(other), other.tStart),
          severity: round4(clampD(diff / (diff + 1800.0), 0.0, 1.0) * 0.5),
          hint: 'File modification times change on export, so the capture timestamp is preferred.',
        ));
      }
    }

    // 3. Spatial: a signal's own GPS vs where the location trace says the user was.
    final calByEvent = <String, Signal?>{
      for (final e in events)
        if (e.calendarSignalId != null) e.id: byId[e.calendarSignalId],
    };
    for (final e in events) {
      if (EventKind.isStructural(e.kind) || e.isPlanned) continue;
      for (final l in e.links) {
        final s = byId[l.signalId];
        if (s == null || s.source == Sources.location || s.source == Sources.calendar || s.source == Sources.user || !s.hasGeo) continue;
        final tr = _traceAt(s.tStart, visits, sigs);
        if (tr == null) continue;
        final d = haversineM(s.lat!, s.lon!, tr.lat, tr.lon);
        final sigM = s.locSigmaM ?? PipelineConstants.defaultPhotoLocSigmaM;
        if (d <= sigM + tr.sigma + PipelineConstants.spatialMarginM) continue;
        final cal = calByEvent[e.id];
        var placeLabel = tr.place.isNotEmpty ? tr.place : 'recorded location';
        if (cal != null && cal.hasGeo && haversineM(cal.lat!, cal.lon!, tr.lat, tr.lon) <= 200) {
          final loc = cal.payloadString('location');
          if (loc != null) placeLabel = loc;
        }
        final hintPlace = s.payloadString('place_hint');
        final gpsLabel = hintPlace ?? '${d.toStringAsFixed(0)} m away';
        final traceSig = byId[tr.signalId];
        if (traceSig == null) continue;
        out.add(_build(
          id: stableId('c', ['spatial', s.id, tr.signalId]),
          eventId: e.id,
          type: 'spatial',
          claimA: _claim('Location trace: $placeLabel', traceSig, ConfidenceEngine.geoClaimConfidence(traceSig), [tr.lat, tr.lon]),
          claimB: _claim('${sourceName(s)} GPS: $gpsLabel', s, ConfidenceEngine.geoClaimConfidence(s), [s.lat, s.lon]),
          severity: round4(clampD(0.7 * d / (d + 400.0), 0.0, 1.0)),
          hint: 'EXIF GPS can be a stale last-known fix, so the photo may have been taken elsewhere than its GPS says.',
        ));
      }
    }

    // 4. Existence: planned event, but the location trace puts the user elsewhere.
    for (final e in events) {
      if (!e.isPlanned || e.lat == null || e.lon == null) continue;
      final cal = byId[e.calendarSignalId ?? ''];
      if (cal == null) continue;
      final mid = (e.tStart + e.tEnd) ~/ 2;
      final tr = _traceAt(mid, visits, sigs);
      if (tr == null) continue;
      final d = haversineM(e.lat!, e.lon!, tr.lat, tr.lon);
      final sigM = cal.locSigmaM ?? 100.0;
      if (d <= sigM + tr.sigma + 200.0) continue;
      final traceSig = byId[tr.signalId];
      if (traceSig == null) continue;
      out.add(_build(
        id: stableId('c', ['existence', cal.id, tr.signalId]),
        eventId: e.id,
        type: 'existence',
        claimA: _claim('Calendar: ${e.label} planned', cal, ConfidenceEngine.timeClaimConfidence(cal), cal.tStart),
        claimB: _claim('Location trace: ${d.toStringAsFixed(0)} m from the venue', traceSig, ConfidenceEngine.geoClaimConfidence(traceSig), [tr.lat, tr.lon]),
        severity: 0.5,
        hint: 'A calendar entry is a plan; the location trace suggests you were elsewhere.',
      ));
    }

    // 5. Attribution: same document handled under different accounts.
    final docs = <String, List<Signal>>{};
    for (final s in sigs) {
      final d = s.payload['doc'];
      if (d is String && s.payload['account'] is String) docs.putIfAbsent(d, () => []).add(s);
    }
    final docKeys = docs.keys.toList()..sort();
    for (final doc in docKeys) {
      final group = docs[doc]!;
      final accounts = {for (final g in group) g.payload['account'].toString()};
      if (accounts.length < 2) continue;
      group.sort((a, b) => cmpChain([a.tStart.compareTo(b.tStart), a.id.compareTo(b.id)]));
      final a = group.first;
      final b = group.firstWhere((g) => g.payload['account'] != a.payload['account']);
      final eventId = evOf[a.id] ?? evOf[b.id];
      if (eventId == null) continue;
      out.add(_build(
        id: stableId('c', ['attribution', a.id, b.id]),
        eventId: eventId,
        type: 'attribution',
        claimA: _claim('${sourceName(a)}: ${a.payload['account']}', a, ConfidenceEngine.timeClaimConfidence(a), a.payload['account']),
        claimB: _claim('${sourceName(b)}: ${b.payload['account']}', b, ConfidenceEngine.timeClaimConfidence(b), b.payload['account']),
        severity: 0.3,
        hint: "'$doc' was handled under two different accounts.",
      ));
    }

    // 6. Sequence: sent from the venue after the trace says the user left.
    final ordered = [...sigs]..sort((a, b) => cmpChain([a.tStart.compareTo(b.tStart), a.id.compareTo(b.id)]));
    for (final v in visits) {
      for (final s in ordered) {
        if ((s.source != Sources.message && s.source != Sources.photo) || s.kind == 'mtime' || !s.hasGeo) continue;
        if (!(v.tEnd + math.max(s.tSigmaS, 300.0) < s.tStart && s.tStart <= v.tEnd + 7200)) continue;
        if (haversineM(v.lat, v.lon, s.lat!, s.lon!) > 100.0 + (s.locSigmaM ?? 0.0)) continue;
        final eventId = evOf[s.id];
        final traceSig = byId[v.signalIds.last];
        if (eventId == null || traceSig == null) continue;
        out.add(_build(
          id: stableId('c', ['sequence', s.id, v.id]),
          eventId: eventId,
          type: 'sequence',
          claimA: _claim('Location trace: left at ${hhmm(v.tEnd)}', traceSig, ConfidenceEngine.timeClaimConfidence(traceSig), v.tEnd),
          claimB: _claim('${sourceName(s)}: sent from the venue at ${hhmm(s.tStart)}', s, ConfidenceEngine.timeClaimConfidence(s), s.tStart),
          severity: 0.4,
          hint: 'The signal places you at the venue after the trace says you left.',
        ));
      }
    }

    out.sort((a, b) => cmpChain([a.eventId.compareTo(b.eventId), a.type.compareTo(b.type), a.id.compareTo(b.id)]));
    return out;
  }
}
