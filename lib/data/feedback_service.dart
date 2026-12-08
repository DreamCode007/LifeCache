import '../companion/sessions/session_engine.dart';
import '../core/models/enums.dart';
import '../core/models/graph.dart';
import '../core/models/signal.dart';
import '../core/utils/time_utils.dart';
import '../ingestion/adapters/normalizer.dart';
import '../pipeline/pipeline_orchestrator.dart';
import 'companion_repository.dart';
import 'graph_repository.dart';

/// Turns the person's decisions into immutable evidence and re-runs the affected day.
/// History is never edited: a correction is a new row, and the derived graph is recomputed.
class FeedbackService {
  FeedbackService(this._graph, this._companion, this._pipeline);

  final GraphRepository _graph;
  final CompanionRepository _companion;
  final PipelineOrchestrator _pipeline;

  Future<void> _apply(String kind, Map<String, Object?> payload, int dayEpoch) async {
    await _graph.insertSignals([Normalizer.feedback(kind, payload)]);
    await _pipeline.rebuildDay(TimeUtils.dayStart(TimeUtils.toDate(dayEpoch)));
  }

  Future<void> confirmEvent(LifeEvent e) => _apply(FeedbackKind.confirmEvent, {'event_id': e.id}, e.tStart);
  Future<void> rejectEvent(LifeEvent e) => _apply(FeedbackKind.rejectEvent, {'event_id': e.id}, e.tStart);
  Future<void> editLabel(LifeEvent e, String label) => _apply(FeedbackKind.editLabel, {'event_id': e.id, 'label': label}, e.tStart);

  /// [chosen] is `a` or `b`.
  Future<void> resolveContradiction(Contradiction c, String chosen, int dayEpoch) =>
      _apply(FeedbackKind.resolveContradiction, {'contradiction_id': c.id, 'chosen': chosen}, dayEpoch);

  Future<void> confirmInference(Inference i) => _apply(FeedbackKind.confirmInference, {'inference_id': i.id}, i.tStart);
  Future<void> rejectInference(Inference i) => _apply(FeedbackKind.rejectInference, {'inference_id': i.id}, i.tStart);

  /// A journal entry is self-reported evidence. Linked to an event it also becomes a signal that
  /// supports that event (it is placed at the event's own time so the right day sees it).
  Future<void> addJournal(String text, {LifeEvent? event, String? mood}) async {
    final clean = text.trim();
    if (clean.isEmpty) return;
    final now = TimeUtils.nowEpoch();
    await _companion.addJournal(JournalEntry(
      id: CompanionRepository.newJournalId(clean),
      t: now,
      text: clean,
      eventId: event?.id,
      mood: mood,
    ));
    if (event != null) {
      final sig = Normalizer.build(
        source: Sources.journal,
        kind: 'self_report',
        tStartMs: event.tStart * 1000,
        sigmaS: 0,
        key: '${event.id}|${DateTime.now().microsecondsSinceEpoch}',
        text: clean.length > 500 ? clean.substring(0, 500) : clean,
        payload: {'event_id': event.id},
      );
      await _graph.insertSignals([sig]);
      await _pipeline.rebuildDay(TimeUtils.dayStart(TimeUtils.toDate(event.tStart)));
    }
  }

  /// Apply what a guided session decided. Only explicit answers from the person reach here.
  Future<void> applySession(SessionMutations m, DayGraph graph) async {
    final days = <int>{};
    final feedback = <Signal>[];
    LifeEvent? ev(String id) => graph.eventById(id);
    void add(String kind, Map<String, Object?> payload, int t) {
      feedback.add(Normalizer.feedback(kind, payload));
      days.add(TimeUtils.toEpoch(TimeUtils.dayStart(TimeUtils.toDate(t))));
    }

    for (final id in m.confirmEvents) {
      final e = ev(id);
      if (e != null) add(FeedbackKind.confirmEvent, {'event_id': id}, e.tStart);
    }
    for (final id in m.rejectEvents) {
      final e = ev(id);
      if (e != null) add(FeedbackKind.rejectEvent, {'event_id': id}, e.tStart);
    }
    for (final id in m.confirmInferences) {
      for (final i in graph.inferences) {
        if (i.id == id) add(FeedbackKind.confirmInference, {'inference_id': id}, i.tStart);
      }
    }
    for (final id in m.rejectInferences) {
      for (final i in graph.inferences) {
        if (i.id == id) add(FeedbackKind.rejectInference, {'inference_id': id}, i.tStart);
      }
    }
    for (final r in m.resolveContradictions) {
      for (final c in graph.contradictions) {
        if (c.id == r.id) {
          final e = ev(c.eventId);
          if (e != null) {
            add(FeedbackKind.resolveContradiction, {'contradiction_id': c.id, 'chosen': r.resolution == 'prefer_a' ? 'a' : 'b'}, e.tStart);
          }
        }
      }
    }
    if (feedback.isNotEmpty) {
      await _graph.insertSignals(feedback);
      await _pipeline.rebuildDays(days);
    }
    for (final id in m.confirmFacts) {
      await _companion.setFactState(id, 1);
    }
    for (final id in m.dismissFacts) {
      await _companion.setFactState(id, -1);
    }
    for (final f in m.followUps) {
      await addJournal(f);
    }
    final j = m.journalEntry;
    if (j != null && j.trim().isNotEmpty) await addJournal(j);
  }
}
