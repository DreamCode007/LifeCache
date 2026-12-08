import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../core/models/signal.dart';
import '../../core/utils/hash_utils.dart';
import '../../core/utils/text_utils.dart';
import '../../core/utils/time_utils.dart';

/// Converts native observations into canonical [Signal]s: UTC seconds, a stable id, a SHA-256
/// content hash for idempotent ingestion, and a deterministic embedding for any text.
abstract final class Normalizer {
  static const String embedModel = 'hash384-v1';

  static String contentHash({
    required String source,
    required String kind,
    required int tStart,
    required int tEnd,
    required String key,
    double? lat,
    double? lon,
    String text = '',
  }) {
    final canon = [
      source,
      kind,
      '$tStart',
      '$tEnd',
      key,
      lat?.toStringAsFixed(5) ?? '',
      lon?.toStringAsFixed(5) ?? '',
      text,
    ].join('|');
    return sha256.convert(utf8.encode(canon)).toString();
  }

  static Signal build({
    required String source,
    required String kind,
    required int tStartMs,
    int? tEndMs,
    required double sigmaS,
    required String key,
    double? lat,
    double? lon,
    double? locSigmaM,
    String text = '',
    Map<String, Object?> payload = const {},
    String? uri,
  }) {
    final tStart = tStartMs ~/ 1000;
    final tEnd = (tEndMs ?? tStartMs) ~/ 1000;
    final ents = payload['entities'];
    final extra = ents is List ? ents.map((e) => e.toString()).join(' ') : '';
    final emb = text.isEmpty && extra.isEmpty ? null : embedText('$text $extra');
    final p = <String, Object?>{...payload, if (emb != null) 'embedding_model': embedModel};
    return Signal(
      id: stableId('s', [source, kind, key]),
      source: source,
      kind: kind,
      tStart: tStart,
      tEnd: tEnd < tStart ? tStart : tEnd,
      tSigmaS: sigmaS,
      lat: lat,
      lon: lon,
      locSigmaM: locSigmaM,
      text: text,
      payload: p,
      uri: uri,
      contentHash: contentHash(
        source: source, kind: kind, tStart: tStart, tEnd: tEnd, key: key, lat: lat, lon: lon, text: text,
      ),
      embedding: emb,
      ingestedAt: TimeUtils.nowEpoch(),
    );
  }

  /// A signal that records the person's own feedback. Immutable, like all evidence.
  static Signal feedback(String kind, Map<String, Object?> payload, {int? nowEpoch}) {
    final now = nowEpoch ?? TimeUtils.nowEpoch();
    final key = '${DateTime.now().microsecondsSinceEpoch}|${jsonEncode(payload)}';
    return Signal(
      id: stableId('s_user', [kind, key]),
      source: 'user',
      kind: kind,
      tStart: now,
      tEnd: now,
      tSigmaS: 0.0,
      payload: payload,
      contentHash: contentHash(source: 'user', kind: kind, tStart: now, tEnd: now, key: key),
      ingestedAt: now,
    );
  }
}
