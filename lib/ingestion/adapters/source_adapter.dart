import '../../core/models/signal.dart';
import 'native_bridge.dart';

/// One adapter per data source. Adapters only read and convert; they never decide what an
/// observation means. Everything they return is normalised into [Signal]s.
abstract class SourceAdapter {
  SourceAdapter(this.bridge);

  final NativeBridge bridge;

  /// One of the `Sources` constants this adapter produces.
  String get source;

  Future<String> permissionStatus() => bridge.permissionStatus(source);
  Future<String> requestPermission() => bridge.requestPermission(source);

  /// Read everything between [sinceMs] and [untilMs] (UTC epoch milliseconds).
  Future<List<Signal>> collect(int sinceMs, int untilMs);
}

double? numOf(Object? v) => v is num ? v.toDouble() : null;
int? intOf(Object? v) => v is num ? v.toInt() : null;
String? strOf(Object? v) => v is String && v.isNotEmpty ? v : null;
