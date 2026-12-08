import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Holds the database passphrase in the platform keystore (Android Keystore backed). The key never
/// leaves the device and is generated on first launch.
class KeyStore {
  KeyStore([FlutterSecureStorage? storage]) : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;
  static const String _dbKey = 'lifecache.db.key.v1';

  Future<String> databaseKey() async {
    final existing = await _storage.read(key: _dbKey);
    if (existing != null && existing.length >= 32) return existing;
    final rng = Random.secure();
    final bytes = List<int>.generate(32, (_) => rng.nextInt(256));
    final key = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    await _storage.write(key: _dbKey, value: key);
    return key;
  }

  Future<String?> read(String key) => _storage.read(key: key);
  Future<void> write(String key, String value) => _storage.write(key: key, value: value);
  Future<void> delete(String key) => _storage.delete(key: key);
}
