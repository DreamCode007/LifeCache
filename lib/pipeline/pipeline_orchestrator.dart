import '../core/models/graph.dart';
import '../core/models/signal.dart';
import '../core/utils/time_utils.dart';
import '../data/graph_repository.dart';
import 'reconstruction.dart';

/// Runs the pure pipeline over one local day at a time and persists the result.
class PipelineOrchestrator {
  PipelineOrchestrator(this._graph);

  final GraphRepository _graph;

  /// Rebuild a single local day. Returns the number of events written.
  Future<int> rebuildDay(DateTime day) async {
    final start = TimeUtils.dayStart(day);
    final t0 = TimeUtils.toEpoch(start);
    final t1 = TimeUtils.toEpoch(TimeUtils.nextDay(start));
    final signals = await _graph.signalsOverlapping(t0, t1);
    final feedback = await _graph.feedbackSignals();
    final Iterable<Signal> input = [...signals, ...feedback];
    final result = Reconstruction.run(input.toList());
    await _graph.replaceWindow(t0, t1, result);
    return result.events.where((e) => e.tStart >= t0 && e.tStart < t1).length;
  }

  /// Rebuild several days (epoch seconds of each local day start). Idempotent.
  Future<void> rebuildDays(Iterable<int> dayStarts) async {
    final seen = <int>{};
    for (final d in dayStarts) {
      final local = TimeUtils.dayStart(TimeUtils.toDate(d));
      if (seen.add(TimeUtils.toEpoch(local))) await rebuildDay(local);
    }
  }

  /// Local-day starts touched by a set of signals (including the day an interval ends on).
  static Set<int> daysOf(Iterable<Signal> signals) {
    final out = <int>{};
    for (final s in signals) {
      var d = TimeUtils.dayStart(TimeUtils.toDate(s.tStart));
      final last = TimeUtils.dayStart(TimeUtils.toDate(s.tEnd));
      while (!d.isAfter(last) && out.length < 4000) {
        out.add(TimeUtils.toEpoch(d));
        d = TimeUtils.nextDay(d);
      }
    }
    return out;
  }

  /// Convenience for tests and tools.
  Future<DayGraph> rebuildAndLoad(DateTime day) async {
    await rebuildDay(day);
    final t0 = TimeUtils.toEpoch(TimeUtils.dayStart(day));
    return _graph.loadGraph(t0, t0 + 86400);
  }
}
