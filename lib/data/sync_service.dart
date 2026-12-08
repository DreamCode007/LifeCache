import '../core/models/graph.dart';
import '../core/models/signal.dart';
import '../core/utils/time_utils.dart';
import 'companion_repository.dart';
import 'fastapi_client.dart';
import 'graph_repository.dart';
import 'settings_store.dart';

/// Optional, user-initiated cloud mirror of the derived graph. Raw files, URIs and (by default)
/// signal text never leave the device. Demo data is never uploaded.
class SyncService {
  SyncService(this._graph, this._companion);

  final GraphRepository _graph;
  final CompanionRepository _companion;

  static const int _maxRows = 500;

  Map<String, Object?> _signalJson(Signal s, bool includeText) {
    return {
      'id': s.id,
      'source': s.source,
      'kind': s.kind,
      't_start': s.tStart,
      't_end': s.tEnd,
      't_sigma_s': s.tSigmaS,
      'lat': s.lat,
      'lon': s.lon,
      'loc_sigma_m': s.locSigmaM,
      if (includeText && s.text.isNotEmpty) 'text_content': s.text,
      'payload_json': includeText ? s.payload : {'embedding_model': s.payload['embedding_model']},
      'content_hash': s.contentHash,
      // Embeddings are never uploaded: the on-device hashing embedder is not the cloud model's vector space.
      'ingested_at': s.ingestedAt,
    };
  }

  /// Upload the last [days] days. Returns the number of events uploaded.
  Future<int> syncRecent(FastApiClient api, AppSettings settings, {int days = 30}) async {
    final now = TimeUtils.dayStart(DateTime.now());
    final t0 = TimeUtils.toEpoch(DateTime(now.year, now.month, now.day - days));
    final t1 = TimeUtils.toEpoch(TimeUtils.nextDay(now));
    final g = await _graph.loadGraph(t0, t1);
    final facts = await _companion.facts();
    final demoSignals = {
      for (final s in g.signals.values)
        if (s.payload['demo'] == true) s.id,
    };
    final demoEvents = {
      for (final l in g.links)
        if (demoSignals.contains(l.signalId)) l.eventId,
    };
    final events = [
      for (final e in g.events)
        if (!demoEvents.contains(e.id)) e,
    ];
    final ids = {for (final e in events) e.id};
    final links = [for (final l in g.links) if (ids.contains(l.eventId)) l];
    final sigIds = {for (final l in links) l.signalId};
    final signals = [for (final s in g.signals.values) if (sigIds.contains(s.id)) s];
    final infs = [for (final i in g.inferences) if (ids.contains(i.eventId)) i];
    final cons = [for (final c in g.contradictions) if (ids.contains(c.eventId)) c];
    final cloudFacts = [for (final f in facts) if (f.isConfirmed) f];

    List<List<T>> chunks<T>(List<T> l) => [
          for (var i = 0; i < l.length; i += _maxRows) l.sublist(i, i + _maxRows > l.length ? l.length : i + _maxRows),
        ];

    // Sync in rounds so no table exceeds the per-batch row limit.
    final rounds = [
      chunks(signals).length,
      chunks(events).length,
      chunks(links).length,
      chunks(infs).length,
      chunks(cons).length,
      chunks(cloudFacts).length,
    ].reduce((a, b) => a > b ? a : b);
    for (var r = 0; r < rounds; r++) {
      List<T> part<T>(List<T> l) {
        final c = chunks(l);
        return r < c.length ? c[r] : <T>[];
      }

      await api.syncBatch({
        'signals': [for (final s in part(signals)) _signalJson(s, settings.syncSignalText)],
        'events': [for (final e in part(events)) _eventJson(e)],
        'evidence_links': [for (final l in part(links)) l.toDb()],
        'inferences': [for (final i in part(infs)) _inferenceJson(i)],
        'contradictions': [for (final c in part(cons)) _contradictionJson(c)],
        'memory_facts': [for (final f in part(cloudFacts)) _factJson(f)],
      });
    }
    await _companion.audit('sync.upload', '${events.length} events, ${signals.length} signals', [for (final e in events) e.id]);
    return events.length;
  }

  Map<String, Object?> _eventJson(LifeEvent e) => {
        'id': e.id,
        'label': e.label,
        'kind': e.kind,
        't_start': e.tStart,
        't_end': e.tEnd,
        'place_id': e.placeId,
        'confidence': e.confidence.clamp(0.0, 1.0),
        'status': e.status,
        'user_state': e.userState,
        'parent_id': e.parentId,
        'updated_at': e.updatedAt,
      };

  Map<String, Object?> _inferenceJson(Inference i) => {
        'id': i.id,
        'event_id': i.eventId,
        'kind': i.kind,
        'statement': i.statement,
        'rule_id': i.ruleId,
        'premise_signal_ids': i.premiseSignalIds,
        'premise_event_ids': i.premiseEventIds,
        'confidence': i.confidence.clamp(0.0, 1.0),
        'status': i.status,
        't_start': i.tStart,
        't_end': i.tEnd,
      };

  Map<String, Object?> _contradictionJson(Contradiction c) => {
        'id': c.id,
        'event_id': c.eventId,
        'type': c.type,
        'claim_a': c.claimA,
        'claim_b': c.claimB,
        'severity': c.severity.clamp(0.0, 1.0),
        'resolution': c.resolution,
        'resolved_by': c.resolvedBy,
        'note': c.note,
      };

  Map<String, Object?> _factJson(MemoryFact f) => {
        'id': f.id,
        'subject': f.subject,
        'predicate': f.predicate,
        'object': f.object,
        'confidence': f.confidence,
        'provenance_event_ids': f.provenanceEventIds,
        'user_confirmed': f.userConfirmed,
        'updated_at': f.updatedAt,
      };
}
