import '../core/models/signal.dart';
import '../core/models/graph.dart';

/// Mutable working copy of an event while the clusterer builds it.
class LinkDraft {
  LinkDraft(this.signalId, this.role, this.weight);
  final String signalId;
  final String role;
  final double weight;
}

class EventDraft {
  EventDraft({
    required this.id,
    required this.label,
    required this.kind,
    required this.tStart,
    required this.tEnd,
    this.status = 'observed',
    this.parentId,
    this.placeName,
    this.lat,
    this.lon,
    this.primaryApp,
    this.calendarSignalId,
    this.isPlanned = false,
    List<String>? anchorIds,
    List<LinkDraft>? links,
  })  : anchorIds = anchorIds ?? [],
        links = links ?? [];

  String id;
  String label;
  String kind;
  int tStart;
  int tEnd;
  String status;
  String? userState;
  String? parentId;
  String? placeName;
  double? lat;
  double? lon;
  double confidence = 0.0;
  final List<LinkDraft> links;
  List<double>? embedding;
  Set<String> tokens = <String>{};
  String? primaryApp;
  String? calendarSignalId;
  bool isPlanned;
  final List<String> anchorIds;
}

class Visit {
  Visit({
    required this.id,
    required this.tStart,
    required this.tEnd,
    required this.lat,
    required this.lon,
    required this.locSigmaM,
    required this.sigmaT,
    required this.placeName,
    required this.signalIds,
  });

  final String id;
  final int tStart;
  final int tEnd;
  final double lat;
  final double lon;
  final double locSigmaM;
  final double sigmaT;
  final String? placeName;
  final List<String> signalIds;
}

/// Output of one pipeline run.
class ReconstructionResult {
  const ReconstructionResult({
    required this.signals,
    required this.events,
    required this.links,
    required this.inferences,
    required this.contradictions,
    required this.unclustered,
  });

  /// Aligned signals plus the user's feedback signals.
  final List<Signal> signals;
  final List<LifeEvent> events;
  final List<EvidenceLink> links;
  final List<Inference> inferences;
  final List<Contradiction> contradictions;
  final List<String> unclustered;

  DayGraph toGraph() => DayGraph(
        events: events,
        links: links,
        signals: {for (final s in signals) s.id: s},
        inferences: inferences,
        contradictions: contradictions,
      );
}
