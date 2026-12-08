import '../../core/models/enums.dart';
import '../../core/models/graph.dart';
import '../../core/utils/hash_utils.dart';
import '../../core/utils/time_utils.dart';
import '../advisors/advisor.dart';

/// Proposes long-term memory facts from repeated, evidenced patterns. A proposal is never active:
/// the person confirms, edits or dismisses it, and dismissed proposals are never re-proposed.
abstract final class MemoryConsolidator {
  static List<MemoryFact> propose(DayGraph g, List<MemoryFact> existing, int nowEpoch) {
    final known = {for (final f in existing) f.id};
    final out = <MemoryFact>[];

    void add(String predicate, String object, double conf, List<String> evidence) {
      final id = stableId('m', [predicate, object]);
      if (known.contains(id) || out.any((f) => f.id == id)) return;
      out.add(MemoryFact(
        id: id,
        subject: 'user',
        predicate: predicate,
        object: object,
        confidence: conf.clamp(0.0, 0.9),
        provenanceEventIds: evidence,
        updatedAt: nowEpoch,
      ));
    }

    final real = [
      for (final e in g.events)
        if (e.status != EventStatus.userRejected && e.status != EventStatus.planned) e,
    ];

    // Same kind of event on the same weekday, at least three times.
    final byWeekday = <String, List<LifeEvent>>{};
    for (final e in real) {
      if (e.kind == EventKind.presentation || e.kind == EventKind.classKind || e.kind == EventKind.workout) {
        byWeekday.putIfAbsent('${e.kind}|${TimeUtils.weekdayName(TimeUtils.toDate(e.tStart))}', () => []).add(e);
      }
    }
    final keys = byWeekday.keys.toList()..sort();
    for (final k in keys) {
      final list = byWeekday[k]!;
      if (list.length >= 3) {
        final parts = k.split('|');
        add('${parts.first}_usually_on', parts.last, 0.4 + 0.1 * list.length, [for (final e in list) e.id]);
      }
    }

    // A place visited again and again.
    final places = <String, List<LifeEvent>>{};
    for (final e in real) {
      if (e.kind == EventKind.visit && e.placeId != null) places.putIfAbsent(e.placeId!, () => []).add(e);
    }
    final placeKeys = places.keys.toList()..sort();
    for (final k in placeKeys) {
      final list = places[k]!;
      if (list.length >= 3) {
        final name = list.first.label.startsWith('At ') ? list.first.label.substring(3) : list.first.label;
        add('spends_time_at', name, 0.4 + 0.1 * list.length, [for (final e in list) e.id]);
      }
    }

    // How early they usually start preparing.
    final pairs = AdvisorEngine.prepPairs(g);
    if (pairs.length >= 3) {
      final avg = pairs.fold<int>(0, (a, p) => a + p.$3) ~/ pairs.length;
      final rounded = (avg / 1800).round() * 1800; // nearest half hour keeps the fact stable
      add('usually_prepares_before_presenting', TimeUtils.duration(rounded), 0.4 + 0.1 * pairs.length, [for (final p in pairs) p.$2.id]);
    }
    return out;
  }
}
