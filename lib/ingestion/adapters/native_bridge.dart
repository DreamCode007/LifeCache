import 'package:flutter/services.dart';

/// The only door between Dart and Android system APIs.
///
/// Channel: `ai.lifecache/platform`. The native side (Kotlin) implements these methods. If a method
/// is missing (for example on a desktop build) every call returns `null` and the app falls back
/// to the demo data instead of failing.
///
/// Common arguments: `sinceMs` / `untilMs` (UTC epoch milliseconds).
///
/// * `permissionStatus({source})` / `requestPermission({source})`
///     -> `'granted' | 'denied' | 'permanently_denied' | 'unsupported'`
/// * `getPhotoMetadata` -> `[{id, takenMs, modifiedMs, lat?, lon?, accuracyM?, isScreenshot?, labels?: [String],
///     ocrText?, uri}]`
/// * `getStayPoints` -> `[{startMs, endMs, lat, lon, radiusM, placeName?}]`  (150 m / 10 min clusters)
/// * `getLocationFixes` -> `[{tMs, lat, lon, accuracyM}]`
/// * `getCalendarEvents` -> `[{id, title, startMs, endMs, location?, lat?, lon?, attendeeCount?}]`
/// * `getAppSessions` -> `[{packageName, appName, category?, startMs, endMs}]`
/// * `getVoiceNotes` -> `[{id, startMs, endMs, uri, transcript?}]`
/// * `getHealthIntervals` -> `[{id, kind: 'steps' | 'sleep', startMs, endMs, value}]`
class NativeBridge {
  NativeBridge([MethodChannel? channel]) : _channel = channel ?? const MethodChannel('ai.lifecache/platform');

  final MethodChannel _channel;

  /// Set to false the first time the native side turns out to be missing.
  bool available = true;

  Future<T?> invoke<T>(String method, [Map<String, Object?>? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on MissingPluginException {
      available = false;
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<List<Map<String, Object?>>> list(String method, int sinceMs, int untilMs) async {
    final raw = await invoke<List<Object?>>(method, {'sinceMs': sinceMs, 'untilMs': untilMs});
    if (raw == null) return const [];
    return [
      for (final e in raw)
        if (e is Map) Map<String, Object?>.from(e),
    ];
  }

  Future<String> permissionStatus(String source) async =>
      await invoke<String>('permissionStatus', {'source': source}) ?? 'unsupported';

  Future<String> requestPermission(String source) async =>
      await invoke<String>('requestPermission', {'source': source}) ?? 'unsupported';
}
