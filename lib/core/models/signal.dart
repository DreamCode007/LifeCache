import 'dart:convert';
import 'dart:typed_data';

/// A raw, immutable observation. Corrections create new evidence rows, never edits.
class Signal {
  const Signal({
    required this.id,
    required this.source,
    required this.kind,
    required this.tStart,
    required this.tEnd,
    required this.tSigmaS,
    this.lat,
    this.lon,
    this.locSigmaM,
    this.text = '',
    this.payload = const <String, Object?>{},
    this.uri,
    this.contentHash = '',
    this.embedding,
    this.ingestedAt = 0,
  });

  final String id;
  final String source;
  final String kind;
  final int tStart; // UTC epoch seconds
  final int tEnd;
  final double tSigmaS;
  final double? lat;
  final double? lon;
  final double? locSigmaM;
  final String text;
  final Map<String, Object?> payload;
  final String? uri;
  final String contentHash;
  final List<double>? embedding;
  final int ingestedAt;

  bool get hasGeo => lat != null && lon != null;
  bool get isInterval => tEnd > tStart;

  String? payloadString(String key) {
    final v = payload[key];
    return v is String && v.isNotEmpty ? v : null;
  }

  Signal copyWith({int? tStart, int? tEnd, double? tSigmaS, List<double>? embedding}) => Signal(
        id: id,
        source: source,
        kind: kind,
        tStart: tStart ?? this.tStart,
        tEnd: tEnd ?? this.tEnd,
        tSigmaS: tSigmaS ?? this.tSigmaS,
        lat: lat,
        lon: lon,
        locSigmaM: locSigmaM,
        text: text,
        payload: payload,
        uri: uri,
        contentHash: contentHash,
        embedding: embedding ?? this.embedding,
        ingestedAt: ingestedAt,
      );

  Map<String, Object?> toDb() => {
        'id': id,
        'source': source,
        'kind': kind,
        't_start': tStart,
        't_end': tEnd,
        't_sigma_s': tSigmaS,
        'lat': lat,
        'lon': lon,
        'loc_sigma_m': locSigmaM,
        'text_content': text.isEmpty ? null : text,
        'payload_json': jsonEncode(payload),
        'uri': uri,
        'content_hash': contentHash,
        'embedding': embedding == null ? null : encodeEmbedding(embedding!),
        'ingested_at': ingestedAt,
      };

  factory Signal.fromDb(Map<String, Object?> r) {
    final raw = r['payload_json'] as String?;
    final decoded = raw == null || raw.isEmpty ? null : jsonDecode(raw);
    final emb = r['embedding'];
    return Signal(
      id: r['id']! as String,
      source: r['source']! as String,
      kind: r['kind']! as String,
      tStart: (r['t_start']! as num).toInt(),
      tEnd: (r['t_end']! as num).toInt(),
      tSigmaS: (r['t_sigma_s']! as num).toDouble(),
      lat: (r['lat'] as num?)?.toDouble(),
      lon: (r['lon'] as num?)?.toDouble(),
      locSigmaM: (r['loc_sigma_m'] as num?)?.toDouble(),
      text: (r['text_content'] as String?) ?? '',
      payload: decoded is Map ? Map<String, Object?>.from(decoded) : const <String, Object?>{},
      uri: r['uri'] as String?,
      contentHash: (r['content_hash'] as String?) ?? '',
      embedding: emb is Uint8List ? decodeEmbedding(emb) : null,
      ingestedAt: (r['ingested_at'] as num?)?.toInt() ?? 0,
    );
  }

  static Uint8List encodeEmbedding(List<double> v) {
    final bd = ByteData(v.length * 4);
    for (var i = 0; i < v.length; i++) {
      bd.setFloat32(i * 4, v[i], Endian.little);
    }
    return bd.buffer.asUint8List();
  }

  static List<double> decodeEmbedding(Uint8List b) {
    final bd = ByteData.view(b.buffer, b.offsetInBytes, b.lengthInBytes);
    return List<double>.generate(b.lengthInBytes ~/ 4, (i) => bd.getFloat32(i * 4, Endian.little));
  }
}
