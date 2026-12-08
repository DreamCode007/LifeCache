import '../core/models/enums.dart';
import '../core/models/graph.dart';
import '../core/models/timeline.dart';
import '../pipeline/assembler.dart';
import 'deterministic_time_parser.dart';
import 'hybrid_retriever.dart';

enum AskMode { grounded, window, ambiguous, empty }

class AskResult {
  const AskResult({
    required this.question,
    required this.mode,
    this.time,
    this.window,
    this.candidates = const [],
    this.focusEventId,
    this.emptyReason = '',
    this.keywords = const [],
  });

  final String question;
  final AskMode mode;
  final TimeResolution? time;
  final AssembledWindow? window;
  final List<ScoredEvent> candidates;
  final String? focusEventId;
  final String emptyReason;
  final List<String> keywords;
}

/// Ask engine: deterministic time parse, hybrid retrieval, then assembly of grounded nodes.
/// The language model (if any) only phrases what this returns.
class QueryEngine {
  QueryEngine(this.graph) : _retriever = HybridRetriever(_docsOf(graph));

  final DayGraph graph;
  final HybridRetriever _retriever;

  static List<RetrievalDoc> _docsOf(DayGraph g) => [
        for (final e in g.events)
          RetrievalDoc(
            event: e,
            text: [
              for (final l in g.linksOf(e.id))
                if (l.role != LinkRole.weak && (g.signals[l.signalId]?.text.isNotEmpty ?? false)) g.signals[l.signalId]!.text,
            ].join(' '),
          ),
      ];

  AskResult answer(String question, DateTime now) {
    final time = DeterministicTimeParser.parse(question, now);
    final r = _retriever.search(question, time);
    if (r.keywords.isEmpty) {
      if (time == null) {
        return AskResult(
          question: question,
          mode: AskMode.empty,
          emptyReason: 'Ask about a time ("yesterday afternoon") or a topic ("my presentation").',
        );
      }
      final w = Assembler.assembleWindow(graph, time.start, time.end - 1);
      if (w.isEmpty) {
        return AskResult(
          question: question,
          mode: AskMode.empty,
          time: time,
          window: w,
          emptyReason: 'Nothing was recorded for ${time.label}.',
        );
      }
      return AskResult(question: question, mode: AskMode.window, time: time, window: w);
    }
    if (r.ranked.isEmpty) {
      return AskResult(
        question: question,
        mode: AskMode.empty,
        time: time,
        keywords: r.keywords,
        emptyReason: time == null
            ? 'No events match that yet.'
            : 'No events match that during ${time.label}.',
      );
    }
    if (r.ambiguous) {
      return AskResult(
        question: question,
        mode: AskMode.ambiguous,
        time: time,
        candidates: r.ranked.take(3).toList(),
        keywords: r.keywords,
      );
    }
    return focus(question, r.ranked.first.event.id, time: time, keywords: r.keywords) ??
        AskResult(question: question, mode: AskMode.empty, emptyReason: 'No events match that yet.');
  }

  /// Ground the answer on one event (used when the person taps a candidate chip).
  AskResult? focus(String question, String eventId, {TimeResolution? time, List<String> keywords = const []}) {
    final e = graph.eventById(eventId);
    if (e == null) return null;
    final parent = e.parentId == null ? null : graph.eventById(e.parentId!);
    final t0 = parent?.tStart ?? e.tStart;
    final t1 = parent?.tEnd ?? e.tEnd;
    final w = Assembler.assembleWindow(graph, t0, t1);
    return AskResult(
      question: question,
      mode: AskMode.grounded,
      time: time,
      window: w,
      focusEventId: e.id,
      keywords: keywords,
    );
  }
}
