import 'dart:convert';

import 'signal.dart';

class LifeEvent {
  const LifeEvent({
    required this.id,
    required this.label,
    required this.kind,
    required this.tStart,
    required this.tEnd,
    required this.confidence,
    required this.status,
    this.placeId,
    this.userState,
    this.parentId,
    this.updatedAt = 0,
  });

  final String id;
  final String label;
  final String kind;
  final int tStart;
  final int tEnd;
  final double confidence;
  final String status;
  final String? placeId;
  final String? userState; // confirmed | dismissed | edited
  final String? parentId;
  final int updatedAt;

  Map<String, Object?> toDb() => {
        'id': id,
        'label': label,
        'kind': kind,
        't_start': tStart,
        't_end': tEnd,
        'place_id': placeId,
        'confidence': confidence,
        'status': status,
        'user_state': userState,
        'parent_id': parentId,
        'updated_at': updatedAt,
      };

  factory LifeEvent.fromDb(Map<String, Object?> r) => LifeEvent(
        id: r['id']! as String,
        label: r['label']! as String,
        kind: r['kind']! as String,
        tStart: (r['t_start']! as num).toInt(),
        tEnd: (r['t_end']! as num).toInt(),
        confidence: (r['confidence']! as num).toDouble(),
        status: r['status']! as String,
        placeId: r['place_id'] as String?,
        userState: r['user_state'] as String?,
        parentId: r['parent_id'] as String?,
        updatedAt: (r['updated_at'] as num?)?.toInt() ?? 0,
      );
}

class EvidenceLink {
  const EvidenceLink({required this.eventId, required this.signalId, required this.role, required this.weight});

  final String eventId;
  final String signalId;
  final String role;
  final double weight;

  Map<String, Object?> toDb() => {'event_id': eventId, 'signal_id': signalId, 'role': role, 'weight': weight};

  factory EvidenceLink.fromDb(Map<String, Object?> r) => EvidenceLink(
        eventId: r['event_id']! as String,
        signalId: r['signal_id']! as String,
        role: r['role']! as String,
        weight: (r['weight']! as num).toDouble(),
      );
}

class Inference {
  const Inference({
    required this.id,
    required this.eventId,
    required this.kind,
    required this.statement,
    required this.ruleId,
    required this.premiseSignalIds,
    required this.premiseEventIds,
    required this.confidence,
    required this.status,
    this.tStart = 0,
    this.tEnd = 0,
  });

  final String id;
  final String eventId;
  final String kind; // gap_fill | unattended_intent | causal_sequence
  final String statement;
  final String ruleId;
  final List<String> premiseSignalIds;
  final List<String> premiseEventIds;
  final double confidence;
  final String status; // inferred | user_confirmed | user_rejected
  final int tStart;
  final int tEnd;

  int get midpoint => (tStart + tEnd) ~/ 2;

  Inference copyWith({double? confidence, String? status}) => Inference(
        id: id,
        eventId: eventId,
        kind: kind,
        statement: statement,
        ruleId: ruleId,
        premiseSignalIds: premiseSignalIds,
        premiseEventIds: premiseEventIds,
        confidence: confidence ?? this.confidence,
        status: status ?? this.status,
        tStart: tStart,
        tEnd: tEnd,
      );

  Map<String, Object?> toDb() => {
        'id': id,
        'event_id': eventId,
        'kind': kind,
        'statement': statement,
        'rule_id': ruleId,
        'premise_signal_ids': jsonEncode(premiseSignalIds),
        'premise_event_ids': jsonEncode(premiseEventIds),
        'confidence': confidence,
        'status': status,
        't_start': tStart,
        't_end': tEnd,
      };

  factory Inference.fromDb(Map<String, Object?> r) => Inference(
        id: r['id']! as String,
        eventId: r['event_id']! as String,
        kind: r['kind']! as String,
        statement: r['statement']! as String,
        ruleId: r['rule_id']! as String,
        premiseSignalIds: _strList(r['premise_signal_ids']),
        premiseEventIds: _strList(r['premise_event_ids']),
        confidence: (r['confidence']! as num).toDouble(),
        status: r['status']! as String,
        tStart: (r['t_start'] as num?)?.toInt() ?? 0,
        tEnd: (r['t_end'] as num?)?.toInt() ?? 0,
      );
}

class Contradiction {
  const Contradiction({
    required this.id,
    required this.eventId,
    required this.type,
    required this.claimA,
    required this.claimB,
    required this.severity,
    this.resolution,
    this.resolvedBy,
    this.note = '',
  });

  final String id;
  final String eventId;
  final String type; // temporal | spatial | existence | attribution | sequence
  final Map<String, Object?> claimA;
  final Map<String, Object?> claimB;
  final double severity;
  final String? resolution; // prefer_a | prefer_b | kept_both | user_resolved
  final String? resolvedBy; // rule | user
  final String note;

  /// Open contradictions still reduce confidence and are surfaced to the person.
  bool get isOpen => resolution == null || resolution == 'kept_both';

  String get labelA => (claimA['label'] as String?) ?? 'Claim A';
  String get labelB => (claimB['label'] as String?) ?? 'Claim B';
  double get confidenceA => (claimA['confidence'] as num?)?.toDouble() ?? 0;
  double get confidenceB => (claimB['confidence'] as num?)?.toDouble() ?? 0;
  String? get signalIdA => claimA['signal_id'] as String?;
  String? get signalIdB => claimB['signal_id'] as String?;

  /// 'a' / 'b' when the person (or a rule) picked a side.
  String? get chosen {
    if (resolution == 'prefer_a') return 'a';
    if (resolution == 'prefer_b') return 'b';
    if (resolution == 'user_resolved' && note.startsWith('chosen=')) return note.substring(7);
    return null;
  }

  Contradiction copyWith({String? resolution, String? resolvedBy, String? note}) => Contradiction(
        id: id,
        eventId: eventId,
        type: type,
        claimA: claimA,
        claimB: claimB,
        severity: severity,
        resolution: resolution ?? this.resolution,
        resolvedBy: resolvedBy ?? this.resolvedBy,
        note: note ?? this.note,
      );

  Map<String, Object?> toDb() => {
        'id': id,
        'event_id': eventId,
        'type': type,
        'claim_a': jsonEncode(claimA),
        'claim_b': jsonEncode(claimB),
        'severity': severity,
        'resolution': resolution,
        'resolved_by': resolvedBy,
        'note': note,
      };

  factory Contradiction.fromDb(Map<String, Object?> r) => Contradiction(
        id: r['id']! as String,
        eventId: r['event_id']! as String,
        type: r['type']! as String,
        claimA: _map(r['claim_a']),
        claimB: _map(r['claim_b']),
        severity: (r['severity']! as num).toDouble(),
        resolution: r['resolution'] as String?,
        resolvedBy: r['resolved_by'] as String?,
        note: (r['note'] as String?) ?? '',
      );
}

class MemoryFact {
  const MemoryFact({
    required this.id,
    required this.subject,
    required this.predicate,
    required this.object,
    required this.confidence,
    required this.provenanceEventIds,
    this.userConfirmed = 0,
    this.updatedAt = 0,
  });

  final String id;
  final String subject;
  final String predicate;
  final String object;
  final double confidence;
  final List<String> provenanceEventIds;

  /// 0 = proposed, 1 = confirmed, -1 = dismissed.
  final int userConfirmed;
  final int updatedAt;

  bool get isProposed => userConfirmed == 0;
  bool get isConfirmed => userConfirmed == 1;

  MemoryFact copyWith({int? userConfirmed, String? object, int? updatedAt}) => MemoryFact(
        id: id,
        subject: subject,
        predicate: predicate,
        object: object ?? this.object,
        confidence: confidence,
        provenanceEventIds: provenanceEventIds,
        userConfirmed: userConfirmed ?? this.userConfirmed,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, Object?> toDb() => {
        'id': id,
        'subject': subject,
        'predicate': predicate,
        'object': object,
        'confidence': confidence,
        'provenance_event_ids': jsonEncode(provenanceEventIds),
        'user_confirmed': userConfirmed,
        'updated_at': updatedAt,
      };

  factory MemoryFact.fromDb(Map<String, Object?> r) => MemoryFact(
        id: r['id']! as String,
        subject: r['subject']! as String,
        predicate: r['predicate']! as String,
        object: r['object']! as String,
        confidence: (r['confidence']! as num).toDouble(),
        provenanceEventIds: _strList(r['provenance_event_ids']),
        userConfirmed: (r['user_confirmed'] as num?)?.toInt() ?? 0,
        updatedAt: (r['updated_at'] as num?)?.toInt() ?? 0,
      );
}

class JournalEntry {
  const JournalEntry({
    required this.id,
    required this.t,
    required this.text,
    this.eventId,
    this.mood,
    this.audioUri,
    this.provenance = 'self_reported',
  });

  final String id;
  final int t;
  final String text;
  final String? eventId;
  final String? mood; // energized | reflective | strained | calm
  final String? audioUri;
  final String provenance;

  Map<String, Object?> toDb() => {
        'id': id,
        't': t,
        'event_id': eventId,
        'text': text,
        'mood': mood,
        'audio_uri': audioUri,
        'provenance': provenance,
      };

  factory JournalEntry.fromDb(Map<String, Object?> r) => JournalEntry(
        id: r['id']! as String,
        t: (r['t']! as num).toInt(),
        text: r['text']! as String,
        eventId: r['event_id'] as String?,
        mood: r['mood'] as String?,
        audioUri: r['audio_uri'] as String?,
        provenance: (r['provenance'] as String?) ?? 'self_reported',
      );
}

List<String> _strList(Object? raw) {
  if (raw is String && raw.isNotEmpty) {
    final d = jsonDecode(raw);
    if (d is List) return [for (final e in d) e.toString()];
  }
  return const [];
}

Map<String, Object?> _map(Object? raw) {
  if (raw is String && raw.isNotEmpty) {
    final d = jsonDecode(raw);
    if (d is Map) return Map<String, Object?>.from(d);
  }
  return const <String, Object?>{};
}

/// Everything the assembler, retrieval, insights and advisors read. Built from the database or
/// straight from a pipeline run.
class DayGraph {
  const DayGraph({
    required this.events,
    required this.links,
    required this.signals,
    required this.inferences,
    required this.contradictions,
  });

  static const DayGraph empty = DayGraph(events: [], links: [], signals: {}, inferences: [], contradictions: []);

  final List<LifeEvent> events;
  final List<EvidenceLink> links;
  final Map<String, Signal> signals;
  final List<Inference> inferences;
  final List<Contradiction> contradictions;

  LifeEvent? eventById(String id) {
    for (final e in events) {
      if (e.id == id) return e;
    }
    return null;
  }

  List<EvidenceLink> linksOf(String eventId) => [
        for (final l in links)
          if (l.eventId == eventId) l,
      ];

  List<Contradiction> contradictionsOf(String eventId) => [
        for (final c in contradictions)
          if (c.eventId == eventId) c,
      ];

  List<Inference> inferencesOf(String eventId) => [
        for (final i in inferences)
          if (i.eventId == eventId) i,
      ];
}
