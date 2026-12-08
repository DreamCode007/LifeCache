import 'dart:math' as math;

double clampD(double v, double lo, double hi) => v < lo ? lo : (v > hi ? hi : v);

double round3(double v) => (v * 1000).roundToDouble() / 1000;
double round4(double v) => (v * 10000).roundToDouble() / 10000;

/// Seconds between two intervals (0 when they overlap).
double intervalGap(num aStart, num aEnd, num bStart, num bEnd) =>
    math.max(0.0, math.max((aStart - bEnd).toDouble(), (bStart - aEnd).toDouble()));

double overlapSeconds(num aStart, num aEnd, num bStart, num bEnd) =>
    math.max(0.0, (math.min(aEnd, bEnd) - math.max(aStart, bStart)).toDouble());

double median(List<double> values) {
  final s = [...values]..sort();
  final n = s.length;
  return n.isOdd ? s[n ~/ 2] : (s[n ~/ 2 - 1] + s[n ~/ 2]) / 2.0;
}

/// Lexicographic comparison helper: first non-zero result wins.
int cmpChain(List<int> results) {
  for (final r in results) {
    if (r != 0) return r;
  }
  return 0;
}
