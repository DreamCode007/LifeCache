import '../core/constants/app_config.dart';
import 'companion_repository.dart';

class AppSettings {
  const AppSettings({
    this.displayName = '',
    this.cloudEnabled = false,
    this.apiBaseUrl = '',
    this.supabaseUrl = '',
    this.supabaseAnonKey = '',
    this.syncSignalText = false,
  });

  final String displayName;

  /// Local-only by default. Turning this on lets the app call your own backend.
  final bool cloudEnabled;
  final String apiBaseUrl;
  final String supabaseUrl;
  final String supabaseAnonKey;

  /// Whether raw signal text may be uploaded when syncing. Off by default.
  final bool syncSignalText;

  bool get cloudConfigured => apiBaseUrl.isNotEmpty;
  bool get authConfigured => supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;

  AppSettings copyWith({
    String? displayName,
    bool? cloudEnabled,
    String? apiBaseUrl,
    String? supabaseUrl,
    String? supabaseAnonKey,
    bool? syncSignalText,
  }) =>
      AppSettings(
        displayName: displayName ?? this.displayName,
        cloudEnabled: cloudEnabled ?? this.cloudEnabled,
        apiBaseUrl: apiBaseUrl ?? this.apiBaseUrl,
        supabaseUrl: supabaseUrl ?? this.supabaseUrl,
        supabaseAnonKey: supabaseAnonKey ?? this.supabaseAnonKey,
        syncSignalText: syncSignalText ?? this.syncSignalText,
      );
}

class SettingsStore {
  SettingsStore(this._kv);

  final CompanionRepository _kv;

  Future<AppSettings> load() async {
    final m = await _kv.kvWithPrefix('settings.');
    String s(String k, String fallback) => m['settings.$k'] ?? fallback;
    return AppSettings(
      displayName: s('name', ''),
      cloudEnabled: s('cloud', '0') == '1',
      apiBaseUrl: s('api', AppConfig.apiBaseUrl),
      supabaseUrl: s('supabase_url', AppConfig.supabaseUrl),
      supabaseAnonKey: s('supabase_key', AppConfig.supabaseAnonKey),
      syncSignalText: s('sync_text', '0') == '1',
    );
  }

  Future<void> save(AppSettings a) async {
    await _kv.setKv('settings.name', a.displayName);
    await _kv.setKv('settings.cloud', a.cloudEnabled ? '1' : '0');
    await _kv.setKv('settings.api', a.apiBaseUrl.trim());
    await _kv.setKv('settings.supabase_url', a.supabaseUrl.trim());
    await _kv.setKv('settings.supabase_key', a.supabaseAnonKey.trim());
    await _kv.setKv('settings.sync_text', a.syncSignalText ? '1' : '0');
  }
}
