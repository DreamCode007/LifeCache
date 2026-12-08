import '../../core/models/enums.dart';
import '../../core/models/signal.dart';
import 'normalizer.dart';
import 'source_adapter.dart';

/// Stay points (150 m / 10 min clusters computed natively) and the first fix after leaving a place.
class LocationAdapter extends SourceAdapter {
  LocationAdapter(super.bridge);

  @override
  String get source => Sources.location;

  @override
  Future<List<Signal>> collect(int sinceMs, int untilMs) async {
    final out = <Signal>[];
    for (final r in await bridge.list('getStayPoints', sinceMs, untilMs)) {
      final s = intOf(r['startMs']);
      final e = intOf(r['endMs']);
      final lat = numOf(r['lat']);
      final lon = numOf(r['lon']);
      if (s == null || e == null || lat == null || lon == null) continue;
      final radius = numOf(r['radiusM']) ?? 25.0;
      out.add(Normalizer.build(
        source: Sources.location, kind: 'stay_point', tStartMs: s, tEndMs: e, sigmaS: 15, key: '$s',
        lat: lat, lon: lon, locSigmaM: radius < 12 ? 12 : radius,
        payload: {if (strOf(r['placeName']) != null) 'place_name': strOf(r['placeName'])},
      ));
    }
    for (final r in await bridge.list('getLocationFixes', sinceMs, untilMs)) {
      final t = intOf(r['tMs']);
      final lat = numOf(r['lat']);
      final lon = numOf(r['lon']);
      if (t == null || lat == null || lon == null) continue;
      out.add(Normalizer.build(
        source: Sources.location, kind: 'gps_fix', tStartMs: t, sigmaS: 20, key: '$t',
        lat: lat, lon: lon, locSigmaM: numOf(r['accuracyM']) ?? 25.0,
      ));
    }
    return out;
  }
}
