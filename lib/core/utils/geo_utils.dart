import 'dart:math' as math;

double haversineM(double lat1, double lon1, double lat2, double lon2) {
  const r = 6371000.0;
  final p1 = lat1 * math.pi / 180.0;
  final p2 = lat2 * math.pi / 180.0;
  final dp = p2 - p1;
  final dl = (lon2 - lon1) * math.pi / 180.0;
  final a = math.pow(math.sin(dp / 2), 2) + math.cos(p1) * math.cos(p2) * math.pow(math.sin(dl / 2), 2);
  return 2 * r * math.asin(math.min(1.0, math.sqrt(a)));
}

const String _base32 = '0123456789bcdefghjkmnpqrstuvwxyz';

/// Geohash used as the stable place key (no cloud reverse geocoding).
String geohash(double lat, double lon, {int precision = 7}) {
  var latLo = -90.0, latHi = 90.0, lonLo = -180.0, lonHi = 180.0;
  final sb = StringBuffer();
  var bit = 0, ch = 0;
  var evenBit = true;
  while (sb.length < precision) {
    if (evenBit) {
      final mid = (lonLo + lonHi) / 2;
      if (lon >= mid) {
        ch = (ch << 1) | 1;
        lonLo = mid;
      } else {
        ch = ch << 1;
        lonHi = mid;
      }
    } else {
      final mid = (latLo + latHi) / 2;
      if (lat >= mid) {
        ch = (ch << 1) | 1;
        latLo = mid;
      } else {
        ch = ch << 1;
        latHi = mid;
      }
    }
    evenBit = !evenBit;
    if (++bit == 5) {
      sb.write(_base32[ch]);
      bit = 0;
      ch = 0;
    }
  }
  return sb.toString();
}
