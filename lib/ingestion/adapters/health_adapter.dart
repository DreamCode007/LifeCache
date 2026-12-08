import '../../core/models/enums.dart';
import '../../core/models/signal.dart';
import 'normalizer.dart';
import 'source_adapter.dart';

/// Steps and sleep intervals for the Body & Energy lens. Values are kept as payload only.
class HealthAdapter extends SourceAdapter {
  HealthAdapter(super.bridge);

  @override
  String get source => Sources.health;

  @override
  Future<List<Signal>> collect(int sinceMs, int untilMs) async {
    final out = <Signal>[];
    for (final r in await bridge.list('getHealthIntervals', sinceMs, untilMs)) {
      final id = strOf(r['id']);
      final s = intOf(r['startMs']);
      final e = intOf(r['endMs']);
      final kind = strOf(r['kind']);
      if (id == null || s == null || e == null || kind == null) continue;
      out.add(Normalizer.build(
        source: Sources.health, kind: kind, tStartMs: s, tEndMs: e, sigmaS: 60, key: id,
        payload: {'value': numOf(r['value'])},
      ));
    }
    return out;
  }
}
