import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/database/key_store.dart';
import '../core/utils/time_utils.dart';
import 'fastapi_client.dart' show ApiException;

/// Supabase email/password auth over its REST API (GoTrue). Tokens live in the secure keystore.
class AuthService {
  AuthService(this._keys, {http.Client? client}) : _http = client ?? http.Client();

  final KeyStore _keys;
  final http.Client _http;

  static const _access = 'auth.access';
  static const _refresh = 'auth.refresh';
  static const _expires = 'auth.expires';
  static const _email = 'auth.email';

  Future<String?> email() => _keys.read(_email);

  Future<bool> isSignedIn() async => (await _keys.read(_refresh)) != null;

  Uri _uri(String base, String path) => Uri.parse('${base.replaceAll(RegExp(r'/+$'), '')}/auth/v1/$path');

  Future<void> signIn(String supabaseUrl, String anonKey, String email, String password) =>
      _tokenRequest(supabaseUrl, anonKey, 'token?grant_type=password', {'email': email, 'password': password});

  Future<void> signUp(String supabaseUrl, String anonKey, String email, String password) async {
    final res = await _post(_uri(supabaseUrl, 'signup'), anonKey, {'email': email, 'password': password});
    final body = _decode(res);
    if (res.statusCode >= 300) throw ApiException(_message(body, 'Could not create the account'), res.statusCode);
    if (body['access_token'] is String) await _store(body);
  }

  Future<void> signOut() async {
    for (final k in [_access, _refresh, _expires, _email]) {
      await _keys.delete(k);
    }
  }

  /// A valid access token, refreshing it when it is about to expire. Null when signed out.
  Future<String?> accessToken(String supabaseUrl, String anonKey) async {
    final token = await _keys.read(_access);
    final refresh = await _keys.read(_refresh);
    if (token == null || refresh == null) return null;
    final exp = int.tryParse(await _keys.read(_expires) ?? '') ?? 0;
    if (exp - TimeUtils.nowEpoch() > 60) return token;
    try {
      await _tokenRequest(supabaseUrl, anonKey, 'token?grant_type=refresh_token', {'refresh_token': refresh});
    } on ApiException catch (e) {
      if (e.status == 400 || e.status == 401) await signOut();
      return null;
    }
    return _keys.read(_access);
  }

  Future<void> _tokenRequest(String base, String anonKey, String path, Map<String, Object?> body) async {
    final res = await _post(_uri(base, path), anonKey, body);
    final json = _decode(res);
    if (res.statusCode >= 300) throw ApiException(_message(json, 'Sign-in failed'), res.statusCode);
    await _store(json);
  }

  Future<http.Response> _post(Uri uri, String anonKey, Map<String, Object?> body) async {
    try {
      return await _http
          .post(uri, headers: {'apikey': anonKey, 'Content-Type': 'application/json'}, body: jsonEncode(body))
          .timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw const ApiException('The sign-in service did not respond.', 0);
    } on http.ClientException {
      throw const ApiException('Could not reach the sign-in service.', 0);
    }
  }

  Map<String, Object?> _decode(http.Response r) {
    try {
      final d = jsonDecode(utf8.decode(r.bodyBytes));
      return d is Map ? Map<String, Object?>.from(d) : const {};
    } on FormatException {
      return const {};
    }
  }

  String _message(Map<String, Object?> body, String fallback) {
    final m = body['error_description'] ?? body['msg'] ?? body['message'];
    return m is String && m.isNotEmpty ? m : fallback;
  }

  Future<void> _store(Map<String, Object?> j) async {
    final access = j['access_token'];
    final refresh = j['refresh_token'];
    if (access is! String || refresh is! String) throw const ApiException('Unexpected response from the sign-in service.', 0);
    final expiresIn = (j['expires_in'] as num?)?.toInt() ?? 3600;
    await _keys.write(_access, access);
    await _keys.write(_refresh, refresh);
    await _keys.write(_expires, '${TimeUtils.nowEpoch() + expiresIn}');
    final user = j['user'];
    final mail = user is Map ? user['email'] : null;
    if (mail is String) await _keys.write(_email, mail);
  }
}
