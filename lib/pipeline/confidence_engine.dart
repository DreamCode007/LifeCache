import 'dart:math' as math;

import '../core/constants/app_constants.dart';
import '../core/models/enums.dart';
import '../core/models/signal.dart';
import '../core/models/timeline.dart';

/// Explainable noisy-OR confidence model (architecture guide, section 9).
abstract final class ConfidenceEngine {
  static const Map<String, double> _reliability = {
    'photo:exif': 0.90,
    'photo:mtime': 0.50,
    'screenshot:ocr': 0.60,
    'audio:transcript': 0.70,
    'audio:voice_note': 0.70,
    'location:stay_point': 0.85,
    'location:gps_fix': 0.85,
    'calendar:event_intent': 0.55,
    'usage:app_session': 0.90,
    'document:share': 0.90,
    'document:modified': 0.50,
  };
  static const Map<String, double> _sourceDefault = {
    'message': 0.95,
    'health': 0.85,
    'journal': 0.95,
    'user': 0.95,
  };

  static double sourceReliability(String source, String kind) =>
      _reliability['$source:$kind'] ?? _sourceDefault[source] ?? 0.50;

  static double pTime(double sigmaS) => 1.0 / (1.0 + sigmaS / 300.0);

  static double pGeo(double? locSigmaM) => locSigmaM == null ? 1.0 : 1.0 / (1.0 + locSigmaM / 100.0);

  /// c_i = r_source * p_time * p_geo
  static double signalConfidence(Signal s) => sourceReliability(s.source, s.kind) * pTime(s.tSigmaS) * pGeo(s.locSigmaM);

  static double timeClaimConfidence(Signal s) => sourceReliability(s.source, s.kind) * pTime(s.tSigmaS);

  static double geoClaimConfidence(Signal s) => sourceReliability(s.source, s.kind) * pGeo(s.locSigmaM);

  static List<_Scored> _scored(List<Signal> signals) {
    final list = [for (final s in signals) _Scored(signalConfidence(s), s)];
    // The strongest signal of each source counts fully; repeats are discounted.
    list.sort((a, b) {
      final c = b.c.compareTo(a.c);
      if (c != 0) return c;
      final s = a.s.source.compareTo(b.s.source);
      return s != 0 ? s : a.s.id.compareTo(b.s.id);
    });
    return list;
  }

  /// C_final = noisy-OR with source diversity, then the contradiction penalty.
  static double eventConfidence(List<Signal> linked, double maxOpenSeverity) {
    if (linked.isEmpty) return 0.0;
    final seen = <String, int>{};
    var product = 1.0;
    for (final sc in _scored(linked)) {
      final n = seen[sc.s.source] ?? 0;
      final d = n == 0 ? PipelineConstants.diversityFirst : PipelineConstants.diversityRepeat;
      seen[sc.s.source] = n + 1;
      product *= 1.0 - sc.c * d;
    }
    final cEvent = 1.0 - product;
    final penalty = 1.0 - PipelineConstants.contradictionPenalty * maxOpenSeverity;
    return (cEvent * penalty).clamp(0.0, 1.0);
  }

  /// conf = min(cap, prior * PRODUCT(premise_conf) ^ 0.5)
  static double inferenceConfidence(double prior, List<double> premiseConfidences, double cap) {
    var prod = 1.0;
    for (final c in premiseConfidences) {
      prod *= c;
    }
    return math.min(cap, prior * math.sqrt(prod));
  }

  static Band band(double conf) {
    if (conf >= PipelineConstants.bandStrong) return Band.strong;
    if (conf >= PipelineConstants.bandLikely) return Band.likely;
    if (conf >= PipelineConstants.bandWeak) return Band.weak;
    return Band.hidden;
  }

  /// The arithmetic behind a ring: tap a node and see exactly how its number was computed.
  static ConfidenceBreakdown explain(List<Signal> linked, double maxOpenSeverity) {
    final seen = <String, int>{};
    final rows = <ConfidenceRow>[];
    var product = 1.0;
    for (final sc in _scored(linked)) {
      final n = seen[sc.s.source] ?? 0;
      final d = n == 0 ? PipelineConstants.diversityFirst : PipelineConstants.diversityRepeat;
      seen[sc.s.source] = n + 1;
      product *= 1.0 - sc.c * d;
      rows.add(ConfidenceRow(
        signalId: sc.s.id,
        source: sc.s.source,
        kind: sc.s.kind,
        reliability: sourceReliability(sc.s.source, sc.s.kind),
        pTime: pTime(sc.s.tSigmaS),
        pGeo: pGeo(sc.s.locSigmaM),
        confidence: sc.c,
        diversity: d,
        contribution: sc.c * d,
      ));
    }
    final noisyOr = rows.isEmpty ? 0.0 : 1.0 - product;
    final penalty = 1.0 - PipelineConstants.contradictionPenalty * maxOpenSeverity;
    final fin = (noisyOr * penalty).clamp(0.0, 1.0);
    return ConfidenceBreakdown(
      rows: rows,
      noisyOr: noisyOr,
      maxSeverity: maxOpenSeverity,
      penalty: penalty,
      finalConfidence: fin,
      band: band(fin),
    );
  }
}

class _Scored {
  const _Scored(this.c, this.s);
  final double c;
  final Signal s;
}
