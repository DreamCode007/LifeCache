import 'dart:math' as math;

import '../core/models/enums.dart';
import '../core/models/graph.dart';
import '../core/utils/math_utils.dart';
import '../core/utils/text_utils.dart';
import 'deterministic_time_parser.dart';

/// An event plus the text that describes it (label and evidence text) for retrieval.
class RetrievalDoc {
  const RetrievalDoc({required this.event, required this.text});
  final LifeEvent event;
  final String text;
}

class ScoredEvent {
  const ScoredEvent({required this.event, required this.score, required this.keyword, required this.vector});
  final LifeEvent event;
  final double score;
  final double keyword;
  final double vector;
}

class RetrievalResult {
  const RetrievalResult({required this.ranked, required this.ambiguous, required this.keywords});
  final List<ScoredEvent> ranked;
  final bool ambiguous;
  final List<String> keywords;
}

/// Hybrid retrieval: time filter first, then keyword and vector similarity.
class HybridRetriever {
  HybridRetriever(this.docs);

  final List<RetrievalDoc> docs;
  final Map<String, List<double>?> _embeddings = {};
  final Map<String, Set<String>> _stems = {};

  static const Set<String> _generic = {
    'what', 'happen', 'happened', 'did', 'do', 'does', 'where', 'when', 'who', 'how', 'show', 'tell', 'me', 'during',
    'about', 'go', 'went', 'time', 'events', 'event', 'things', 'thing', 'after', 'before', 'around', 'any', 'all',
    'were', 'there', 'happening', 'say', 'said', 'find', 'give', 'summary', 'summarize', 'recap', 'was', 'had', 'have',
  };

  static String stem(String t) {
    var s = t;
    if (s.length > 5 && s.endsWith('ing')) {
      s = s.substring(0, s.length - 3);
    } else if (s.length > 4 && s.endsWith('ed')) {
      s = s.substring(0, s.length - 2);
    } else if (s.length > 4 && s.endsWith('es')) {
      s = s.substring(0, s.length - 2);
    } else if (s.length > 3 && s.endsWith('s')) {
      s = s.substring(0, s.length - 1);
    }
    if (s.length > 3 && s.endsWith('e')) s = s.substring(0, s.length - 1);
    return s;
  }

  static bool _matches(String a, String b) =>
      a == b || (math.min(a.length, b.length) >= 5 && (a.startsWith(b) || b.startsWith(a)));

  /// Content words of a question: everything that is not time, filler or a stopword.
  static List<String> keywordsOf(String query, TimeResolution? time) {
    final timeTokens = <String>{
      ...DeterministicTimeParser.timeWords,
      if (time != null)
        for (final m in time.matched) ...tokenize(m),
    };
    final out = <String>[];
    for (final t in tokenize(query)) {
      if (_generic.contains(t) || timeTokens.contains(t)) continue;
      if (RegExp(r'^\d+$').hasMatch(t)) continue;
      if (RegExp(r'^(mon|tue|wed|thu|fri|sat|sun)[a-z]*$').hasMatch(t) && time != null) continue;
      final s = stem(t);
      if (!out.contains(s)) out.add(s);
    }
    return out;
  }

  Set<String> _docStems(RetrievalDoc d) =>
      _stems.putIfAbsent(d.event.id, () => {for (final t in tokenize('${d.event.label} ${d.text}')) stem(t)});

  List<double>? _embedding(RetrievalDoc d) =>
      _embeddings.putIfAbsent(d.event.id, () => embedText('${d.event.label} ${d.text}'));

  RetrievalResult search(String query, TimeResolution? time) {
    final kws = keywordsOf(query, time);
    final qEmb = embedText(kws.join(' '));
    final scored = <ScoredEvent>[];
    for (final d in docs) {
      final e = d.event;
      if (e.status == EventStatus.userRejected) continue;
      if (time != null && intervalGap(e.tStart, e.tEnd, time.start, time.end - 1) > 0) continue;
      var kw = 0.0;
      if (kws.isNotEmpty) {
        final stems = _docStems(d);
        var hit = 0;
        for (final k in kws) {
          if (stems.any((s) => _matches(s, k))) hit++;
        }
        kw = hit / kws.length;
      }
      final emb = _embedding(d);
      final vec = (qEmb != null && emb != null) ? math.max(0.0, cosine(qEmb, emb)) : 0.0;
      if (kw == 0.0 && vec < 0.2) continue;
      // Structural events (visit/arrival/departure) only answer when the words actually point at them.
      if (EventKind.isStructural(e.kind) && kw == 0.0) continue;
      // Asking about a kind of thing ("my presentation", "what did I share") favours events of that kind.
      var kindBoost = 0.0;
      if (kws.isNotEmpty) {
        final kindStems = [for (final k in e.kind.split('_')) stem(k)];
        if (kws.any((k) => kindStems.any((ks) => _matches(ks, k)))) kindBoost = 0.15;
      }
      scored.add(ScoredEvent(event: e, score: 0.6 * kw + 0.4 * vec + kindBoost, keyword: kw, vector: vec));
    }
    scored.sort((a, b) {
      final c = b.score.compareTo(a.score);
      return c != 0 ? c : a.event.id.compareTo(b.event.id);
    });
    final ambiguous = scored.length > 1 &&
        scored[1].keyword > 0 &&
        scored[1].score >= scored[0].score * 0.8 &&
        (scored[0].score - scored[1].score) < 0.1;
    return RetrievalResult(ranked: scored.take(5).toList(), ambiguous: ambiguous, keywords: kws);
  }
}
