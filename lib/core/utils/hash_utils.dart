import 'dart:convert';

const int _fnvOffset = 0xcbf29ce484222325;
const int _fnvPrime = 0x100000001b3;

/// FNV-1a, 64 bit. Relies on 64-bit wrap-around integers (Dart VM / Android).
int fnv1a64(String text) {
  var h = _fnvOffset;
  for (final b in utf8.encode(text)) {
    h ^= b;
    h = h * _fnvPrime;
  }
  return h;
}

/// 16 lowercase hex characters of the unsigned 64-bit value.
String hex16(int v) {
  final hi = ((v >>> 32) & 0xffffffff).toRadixString(16).padLeft(8, '0');
  final lo = (v & 0xffffffff).toRadixString(16).padLeft(8, '0');
  return '$hi$lo';
}

/// Deterministic id: `prefix_` + FNV-1a64 over the `|`-joined parts.
String stableId(String prefix, List<String> parts) => '${prefix}_${hex16(fnv1a64(parts.join('|')))}';
