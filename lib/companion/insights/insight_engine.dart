import '../../core/constants/app_constants.dart';
import '../../core/models/enums.dart';
import '../../core/models/graph.dart';
import '../../core/utils/hash_utils.dart';
import '../../core/utils/math_utils.dart';
import '../../core/utils/time_utils.dart';
import '../advisors/advisor.dart';

class Insight {
  const Insight({
    required this.id,
    required this.advisor,
    required this.title,
    required this.body,
    required this.confidence,
    required this.supportingEventIds,
  });
  final String id;
  final AdvisorId advisor;
  final String title;
  final String body;
  final double confidence;
  final List<String> supportingEventIds;
}

/// Pattern insights. An insight is only shown when its confidence is at least 0.6, at least three
/// events support it, and it has not been shown in the last seven days.
abstract final class InsightEngine {
  static bool _real(LifeEvent e) =>
      !EventKind.isStructural(e.kind) && e.status != EventStatus.userRejected && e.status != EventStatus.planned;

  static List<Insight> compute(DayGraph g, DateTime now, Map<String, int> lastShownEpoch) {
    final since = TimeUtils.toEpoch(now.subtract(const Duration(days: InsightConstants.lookbackDays)));
    final events = [
      for (final e in g.events)
        if (_real(e) && e.tStart >= since) e,
    ]..sort((a, b) => cmpChain([a.tStart.compareTo(b.tStart), a.id.compareTo(b.id)]));
    final out = <Insight>[];

    // 1. Weekday recurrence of a kind of event.
    final groups = <String, List<LifeEvent>>{};
    for (final e in events) {
      if (e.kind == EventKind.presentation || e.kind == EventKind.meeting || e.kind == EventKind.classKind || e.kind == EventKind.workout) {
        final wd = TimeUtils.toDate(e.tStart).weekday;
        groups.putIfAbsent('${e.kind}|$wd', () => []).add(e);
      }
    }
    final keys = groups.keys.toList()..sort();
    for (final k in keys) {
      final list = groups[k]!;
      if (list.length < InsightConstants.minSupportingEvents) continue;
      final kind = k.split('|').first;
      final wd = TimeUtils.weekdays[int.parse(k.split('|').last) - 1];
      final conf = (0.5 + 0.1 * list.length).clamp(0.0, 0.9);
      final plural = kind == EventKind.classKind ? 'Classes' : '${kind[0].toUpperCase()}${kind.substring(1)}s';
      out.add(Insight(
        id: stableId('ins', ['weekday', kind, wd]),
        advisor: AdvisorId.work,
        title: '$plural tend to land on ${wd}s',
        body: '${list.length} of your recent ${kind}s were on a $wd. Knowing that, you can protect the evening before.',
        confidence: conf,
        supportingEventIds: [for (final e in list) e.id],
      ));
    }

    // 2. Preparation lead time: this one against earlier ones.
    final pairs = [
      for (final p in AdvisorEngine.prepPairs(g))
        if (p.$2.tStart >= since) p,
    ];
    if (pairs.length >= InsightConstants.minSupportingEvents) {
      final latest = pairs.last;
      final earlier = pairs.sublist(0, pairs.length - 1);
      final avg = earlier.fold<int>(0, (a, p) => a + p.$3) ~/ earlier.length;
      if (latest.$3 < avg ~/ 2) {
        out.add(Insight(
          id: stableId('ins', ['lead', latest.$2.id]),
          advisor: AdvisorId.work,
          title: 'You started preparing later than usual',
          body: 'You opened your slides ${TimeUtils.duration(latest.$3)} before "${latest.$2.label}". '
              'Your earlier ones averaged ${TimeUtils.duration(avg)}.',
          confidence: (0.6 + 0.05 * pairs.length).clamp(0.0, 0.9),
          supportingEventIds: [for (final p in pairs) p.$2.id],
        ));
      }
    }

    // 3. Speaking: filler words per minute trending down.
    final talks = <(LifeEvent, double)>[];
    for (final e in events) {
      if (e.kind == EventKind.presentation || e.kind == EventKind.speech) {
        for (final l in g.linksOf(e.id)) {
          final v = g.signals[l.signalId]?.payload['fillers_per_min'];
          if (v is num) {
            talks.add((e, v.toDouble()));
            break;
          }
        }
      }
    }
    if (talks.length >= InsightConstants.minSupportingEvents) {
      final first = talks.first.$2;
      final last = talks.last.$2;
      if (last <= first * 0.8) {
        out.add(Insight(
          id: stableId('ins', ['fillers', talks.last.$1.id]),
          advisor: AdvisorId.socialConfidence,
          title: 'Your talks are getting smoother',
          body: 'Filler words fell from ${first.toStringAsFixed(1)} to ${last.toStringAsFixed(1)} a minute across your last ${talks.length} talks.',
          confidence: (0.65 + 0.05 * talks.length).clamp(0.0, 0.9),
          supportingEventIds: [for (final t in talks) t.$1.id],
        ));
      }
    }

    final cooldown = InsightConstants.cooldownDays * 86400;
    final nowS = TimeUtils.toEpoch(now);
    final shown = [
      for (final i in out)
        if (i.confidence >= InsightConstants.minConfidence &&
            i.supportingEventIds.length >= InsightConstants.minSupportingEvents &&
            (lastShownEpoch[i.id] == null || nowS - lastShownEpoch[i.id]! >= cooldown))
          i,
    ]..sort((a, b) => cmpChain([b.confidence.compareTo(a.confidence), a.id.compareTo(b.id)]));
    return shown;
  }
}
