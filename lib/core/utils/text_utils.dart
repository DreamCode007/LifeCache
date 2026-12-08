import 'dart:math' as math;

import '../constants/app_constants.dart';
import 'hash_utils.dart';

const Set<String> stopwords = {
  'the', 'a', 'an', 'and', 'or', 'of', 'to', 'in', 'on', 'at', 'is', 'am', 'are', 'was', 'were', 'be', 'i',
  'we', 'you', 'it', 'this', 'that', 'for', 'with', 'my', 'our', 'your', 'will', 'from', 'by', 'as', 'so',
};

final RegExp _tokenRe = RegExp(r'[a-z0-9]+');

List<String> tokenize(String text) => [
      for (final m in _tokenRe.allMatches(text.toLowerCase()))
        if (m.group(0)!.length >= 2 && !stopwords.contains(m.group(0)!)) m.group(0)!,
    ];

/// Signed feature-hashing bag-of-words embedding (384-d, L2-normalised).
/// Deterministic stand-in for MiniLM; model id [PipelineConstants.embedModelId].
List<double>? embedText(String text) {
  final toks = tokenize(text);
  if (toks.isEmpty) return null;
  final vec = List<double>.filled(PipelineConstants.embedDim, 0.0);
  for (final t in toks) {
    final h = fnv1a64(t);
    final idx = (h & 0xffffffff) % PipelineConstants.embedDim;
    final sign = ((h >>> 40) & 1) == 1 ? -1.0 : 1.0;
    vec[idx] += sign;
  }
  var norm = 0.0;
  for (final v in vec) {
    norm += v * v;
  }
  norm = math.sqrt(norm);
  if (norm == 0) return null;
  return [for (final v in vec) v / norm];
}

double cosine(List<double> a, List<double> b) {
  var dot = 0.0, na = 0.0, nb = 0.0;
  final n = math.min(a.length, b.length);
  for (var i = 0; i < n; i++) {
    dot += a[i] * b[i];
    na += a[i] * a[i];
    nb += b[i] * b[i];
  }
  if (na == 0 || nb == 0) return 0.0;
  return dot / (math.sqrt(na) * math.sqrt(nb));
}

List<double>? meanEmbedding(List<List<double>> vectors) {
  if (vectors.isEmpty) return null;
  final n = vectors.first.length;
  final acc = List<double>.filled(n, 0.0);
  for (final v in vectors) {
    for (var i = 0; i < n; i++) {
      acc[i] += v[i];
    }
  }
  var norm = 0.0;
  for (final x in acc) {
    norm += x * x;
  }
  norm = math.sqrt(norm);
  if (norm == 0) return null;
  return [for (final x in acc) x / norm];
}

double entityOverlap(Set<String> a, Set<String> b) {
  if (a.isEmpty || b.isEmpty) return 0.0;
  var inter = 0;
  for (final t in a) {
    if (b.contains(t)) inter++;
  }
  return inter / math.min(a.length, b.length);
}
