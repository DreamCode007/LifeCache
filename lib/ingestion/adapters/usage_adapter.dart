import '../../core/models/enums.dart';
import '../../core/models/signal.dart';
import 'normalizer.dart';
import 'source_adapter.dart';

/// Foreground app sessions.
class UsageAdapter extends SourceAdapter {
  UsageAdapter(super.bridge);

  @override
  String get source => Sources.usage;

  @override
  Future<List<Signal>> collect(int sinceMs, int untilMs) async {
    final out = <Signal>[];
    for (final r in await bridge.list('getAppSessions', sinceMs, untilMs)) {
      final s = intOf(r['startMs']);
      final e = intOf(r['endMs']);
      final app = strOf(r['appName']);
      if (s == null || e == null || app == null) continue;
      out.add(Normalizer.build(
        source: Sources.usage,
        kind: 'app_session',
        tStartMs: s,
        tEndMs: e,
        sigmaS: 5,
        key: '${strOf(r['packageName']) ?? app}@$s',
        text: app,
        payload: {'app': app, if (strOf(r['category']) != null) 'category': strOf(r['category'])},
      ));
    }
    return out;
  }
}
