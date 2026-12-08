import 'enums.dart';

enum NodeKind { event, signal, inference }

/// One node on the vertical timeline (guide section 13 output contract).
class TimelineNode {
  const TimelineNode({
    required this.id,
    required this.tEpoch,
    required this.label,
    required this.provenance,
    required this.confidence,
    required this.kind,
    this.eventId,
    this.evidenceIds = const [],
    this.sources = const [],
    this.rule,
    this.premises = const [],
    this.hasConflict = false,
    this.eventKind,
    this.tEnd,
    this.userConfirmed = false,
    this.conflict,
  });

  final String id;
  final int tEpoch;
  final int? tEnd;
  final String label;
  final Provenance provenance;
  final double confidence;
  final NodeKind kind;
  final String? eventId; // the event this node opens when tapped
  final List<String> evidenceIds;
  final List<String> sources;
  final String? rule;
  final List<String> premises;
  final bool hasConflict;
  final String? eventKind;
  final bool userConfirmed;

  /// Human-readable summary of the open conflict that concerns this node, if any.
  final String? conflict;

  /// Prefix used by Ledger citations: E (event), S (signal), I (inference).
  String get citationPrefix => switch (kind) {
        NodeKind.event => 'E',
        NodeKind.signal => 'S',
        NodeKind.inference => 'I',
      };
}

class GapBar {
  const GapBar({required this.start, required this.end});
  final int start;
  final int end;
  int get seconds => end - start;
}

/// A timeline row: a node or an uncertainty gap between two nodes.
class TimelineItem {
  const TimelineItem.node(TimelineNode this.node) : gap = null;
  const TimelineItem.gap(GapBar this.gap) : node = null;

  final TimelineNode? node;
  final GapBar? gap;
}

class ConflictSummary {
  const ConflictSummary({required this.id, required this.type, required this.summary, required this.open, required this.eventId});
  final String id;
  final String type;
  final String summary;
  final bool open;
  final String eventId;
}

class AssembledWindow {
  const AssembledWindow({required this.start, required this.end, required this.nodes, required this.conflicts});
  final int start;
  final int end;
  final List<TimelineNode> nodes;
  final List<ConflictSummary> conflicts;

  bool get isEmpty => nodes.isEmpty;

  Set<String> get validIds => {
        for (final n in nodes) ...[n.id, ...n.evidenceIds, ...n.premises],
      };
}

/// One row of the "why this confidence" arithmetic.
class ConfidenceRow {
  const ConfidenceRow({
    required this.signalId,
    required this.source,
    required this.kind,
    required this.reliability,
    required this.pTime,
    required this.pGeo,
    required this.confidence,
    required this.diversity,
    required this.contribution,
  });
  final String signalId;
  final String source;
  final String kind;
  final double reliability;
  final double pTime;
  final double pGeo;
  final double confidence; // c_i
  final double diversity; // d_i
  final double contribution; // c_i * d_i
}

class ConfidenceBreakdown {
  const ConfidenceBreakdown({
    required this.rows,
    required this.noisyOr,
    required this.maxSeverity,
    required this.penalty,
    required this.finalConfidence,
    required this.band,
  });
  final List<ConfidenceRow> rows;
  final double noisyOr;
  final double maxSeverity;
  final double penalty;
  final double finalConfidence;
  final Band band;
}
