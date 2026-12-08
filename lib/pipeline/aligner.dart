import 'dart:math' as math;

import '../core/constants/app_constants.dart';
import '../core/models/signal.dart';
import '../core/utils/math_utils.dart';
import 'confidence_engine.dart';

/// Temporal alignment (architecture guide, section 7): clock-skew calibration and sigma propagation.
abstract final class TimeAligner {
  static const Map<String, int> _causalRank = {'app_session': 0, 'voice_note': 1, 'transcript': 1, 'share': 5};

  static String _key(Signal s) => '${s.source}:${s.kind}';

  /// Per `source:kind` -> (offsetSeconds, sigmaCalSeconds).
  ///
  /// Pairs are signals that describe the same real-world item (`payload.refers_to`). The less
  /// precise side is calibrated. The offset is applied only when at least 5 pairs agree within
  /// 2 minutes; otherwise uncertainty is widened instead of shifting.
  static Map<String, (double, double)> estimateOffsets(List<Signal> sigs) {
    final byId = {for (final s in sigs) s.id: s};
    final diffs = <String, List<double>>{};
    for (final s in sigs) {
      final refId = s.payload['refers_to'];
      final ref = refId is String ? byId[refId] : null;
      if (ref == null) continue;
      final Signal target;
      final Signal reference;
      if (ref.tSigmaS <= s.tSigmaS) {
        target = s;
        reference = ref;
      } else {
        target = ref;
        reference = s;
      }
      diffs.putIfAbsent(_key(target), () => []).add((target.tStart - reference.tStart).toDouble());
    }
    final out = <String, (double, double)>{};
    diffs.forEach((key, ds) {
      final med = median(ds);
      final agree = ds.every((d) => (d - med).abs() <= PipelineConstants.calibrationAgreeS);
      if (ds.length >= PipelineConstants.calibrationMinPairs && agree) {
        out[key] = (med, PipelineConstants.sigmaCalS);
      } else {
        out[key] = (0.0, math.min(PipelineConstants.widenCapS, med.abs() / 2.0));
      }
    });
    return out;
  }

  static Signal alignSignal(Signal s, Map<String, (double, double)> offsets) {
    final (off, sigmaCal) = offsets[_key(s)] ?? (0.0, 0.0);
    final shift = (off + 0.5).floor();
    final sigma = sigmaCal > 0 ? math.sqrt(s.tSigmaS * s.tSigmaS + sigmaCal * sigmaCal) : s.tSigmaS;
    return s.copyWith(tStart: s.tStart - shift, tEnd: s.tEnd - shift, tSigmaS: sigma);
  }

  /// Align and order: by start, then source reliability, then causal hint, then id.
  static List<Signal> alignAll(List<Signal> sigs) {
    final offsets = estimateOffsets(sigs);
    final aligned = [for (final s in sigs) alignSignal(s, offsets)];
    aligned.sort((a, b) => cmpChain([
          a.tStart.compareTo(b.tStart),
          ConfidenceEngine.sourceReliability(b.source, b.kind).compareTo(ConfidenceEngine.sourceReliability(a.source, a.kind)),
          (_causalRank[a.kind] ?? 3).compareTo(_causalRank[b.kind] ?? 3),
          a.id.compareTo(b.id),
        ]));
    return aligned;
  }
}
