import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../companion/sessions/session_engine.dart';
import '../query/narrator.dart';

class ApiException implements Exception {
  const ApiException(this.message, this.status);
  final String message;
  final int status;
  @override
  String toString() => message;
}

/// One server-sent event from an advisor stream.
class AdvisorStreamEvent {
  const AdvisorStreamEvent({
    required this.type,
    this.text = '',
    this.citedIds = const [],
    this.rejected = 0,
    this.mode = '',
  });
  final String type; // start | sentence | notice | error | done
  final String text;
  final List<String> citedIds;
  final int rejected;
  final String mode;
}

class BoardroomPerspective {
  const BoardroomPerspective({
    required this.advisorId,
    required this.name,
    required this.text,
    required this.citedIds,
  });
  final String advisorId;
  final String name;
  final String text;
  final List<String> citedIds;
}

class BoardroomReply {
  const BoardroomReply({
    required this.perspectives,
    required this.consensus,
    required this.mode,
  });
  final List<BoardroomPerspective> perspectives;
  final BoardroomPerspective? consensus;
  final String mode;
}

typedef TokenProvider = Future<String?> Function();

/// Client for the FastAPI companion service. Every call carries the user's JWT.
class FastApiClient {
  FastApiClient({
    required this.baseUrl,
    required this.tokenProvider,
    http.Client? client,
  }) : _http = client ?? http.Client();

  final String baseUrl;
  final TokenProvider tokenProvider;
  final http.Client _http;

  Uri _uri(String path) =>
      Uri.parse('${baseUrl.replaceAll(RegExp(r'/+$'), '')}/api/v1/$path');

  Future<Map<String, String>> _headers({bool allowAnonymous = false}) async {
    final token = await tokenProvider();
    if (token == null && !allowAnonymous) {
      throw const ApiException('Please sign in to use cloud features.', 401);
    }

    return {
      if (token != null) 'Authorization': 'Bearer $token',
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
  }

  Never _fail(http.BaseResponse r, String? body) {
    var msg = 'The service returned an error (${r.statusCode}).';
    if (body != null) {
      try {
        final d = jsonDecode(body);
        if (d is Map && d['detail'] is String) msg = d['detail'] as String;
      } on FormatException {
        // keep the generic message
      }
    }
    if (r.statusCode == 429) msg = 'Too many requests. Please wait a minute.';
    throw ApiException(msg, r.statusCode);
  }

  Future<Map<String, Object?>> _postJson(
    String path,
    Object body, {
    Duration timeout = const Duration(seconds: 60),
  }) async {
    try {
      final res = await _http
          .post(_uri(path), headers: await _headers(), body: jsonEncode(body))
          .timeout(timeout);
      final text = utf8.decode(res.bodyBytes);
      if (res.statusCode >= 300) _fail(res, text);
      final d = jsonDecode(text);
      return d is Map ? Map<String, Object?>.from(d) : const {};
    } on TimeoutException {
      throw const ApiException('The service took too long to answer.', 0);
    } on http.ClientException {
      throw const ApiException('Could not reach the service.', 0);
    }
  }

  Future<bool> healthy() async {
    try {
      final res = await _http
          .get(Uri.parse('${baseUrl.replaceAll(RegExp(r'/+$'), '')}/healthz'))
          .timeout(const Duration(seconds: 8));
      return res.statusCode == 200;
    } on Object {
      return false;
    }
  }

  /// Ask narration. The server validates the language model's output against the Ledger Invariant.
  Future<Narration> narrate(
    String query,
    List<Map<String, Object?>> nodes,
  ) async {
    final j = await _postJson('query/narrate', {
      'query': query,
      'grounded_nodes': nodes,
    });
    return Narration(
      text: (j['narrative'] as String?) ?? '',
      citedIds: [
        for (final c in (j['cited_ids'] as List? ?? const [])) c.toString(),
      ],
      mode: j['mode'] == 'llm' ? 'cloud' : 'local',
      validation: (j['validation_status'] as String?) ?? 'template',
      rejectedCount: (j['rejected_count'] as num?)?.toInt() ?? 0,
    );
  }

  /// Stream an advisor reply. Only ledger-valid sentences are ever emitted by the server.
  Stream<AdvisorStreamEvent> advisorChat({
    required String advisorWireId,
    required String message,
    required List<Map<String, Object?>> nodes,
    required List<String> facts,
    required List<Map<String, String>> history,
  }) async* {
    final req = http.Request('POST', _uri('advisors/$advisorWireId/chat'))
      ..headers.addAll(await _headers(allowAnonymous: true))
      ..headers['Accept'] = 'text/event-stream'
      ..body = jsonEncode({
        'message': message,
        'context_nodes': nodes,
        'recent_facts': facts,
        'history': history,
      });
    final http.StreamedResponse res;
    if (kDebugMode) {
      print('req: $req');
    }
    try {
      res = await _http.send(req).timeout(const Duration(seconds: 30));
    } on TimeoutException {
      throw const ApiException('The advisor did not respond.', 0);
    } on http.ClientException {
      throw const ApiException('Could not reach the advisor.', 0);
    }
    if (res.statusCode >= 300) {
      final body = await res.stream.bytesToString();
      _fail(res, body);
    }
    final lines = res.stream
        .transform(utf8.decoder)
        .transform(const LineSplitter());
    await for (final line in lines) {
      if (!line.startsWith('data:')) continue;
      final raw = line.substring(5).trim();
      if (raw.isEmpty) continue;
      final Object? d;
      if (kDebugMode) {
        print(" Advisor response event: $line");
      }
      try {
        d = jsonDecode(raw);
      } on FormatException {
        continue;
      }
      if (d is! Map) continue;
      yield AdvisorStreamEvent(
        type: (d['type'] as String?) ?? '',
        text: (d['text'] as String?) ?? (d['message'] as String?) ?? '',
        citedIds: [
          for (final c in (d['cited_ids'] as List? ?? const [])) c.toString(),
        ],
        rejected: (d['rejected_count'] as num?)?.toInt() ?? 0,
        mode: (d['mode'] as String?) ?? '',
      );
    }
  }

  Future<BoardroomReply> boardroom({
    required String query,
    required List<String> advisors,
    required List<Map<String, Object?>> nodes,
    required List<String> facts,
  }) async {
    final j = await _postJson('boardroom/deliberate', {
      'query': query,
      'active_advisors': advisors,
      'context_nodes': nodes,
      'recent_facts': facts,
    }, timeout: const Duration(seconds: 90));
    BoardroomPerspective parse(Object? o) {
      final Map<Object?, Object?> m = o is Map ? o : const <Object?, Object?>{};
      return BoardroomPerspective(
        advisorId: (m['advisor_id'] as String?) ?? '',
        name: (m['name'] as String?) ?? '',
        text: (m['text'] as String?) ?? '',
        citedIds: [
          for (final c in (m['cited_ids'] as List? ?? const [])) c.toString(),
        ],
      );
    }

    return BoardroomReply(
      perspectives: [
        for (final p in (j['perspectives'] as List? ?? const [])) parse(p),
      ],
      consensus: j['consensus'] == null ? null : parse(j['consensus']),
      mode: (j['mode'] as String?) ?? 'template',
    );
  }

  Future<SessionTurn> sessionTurn(
    SessionType type,
    int turnIndex,
    String input,
    SessionState state,
  ) async {
    final j = await _postJson('sessions/${type.wire}/turn', {
      'turn_index': turnIndex,
      'user_input': input,
      'session_state': state.toJson(),
    });
    return SessionTurn(
      prompt: (j['next_turn_prompt'] as String?) ?? '',
      isComplete: j['is_complete'] == true,
      mutations: SessionMutations.fromJson(
        Map<String, Object?>.from((j['mutations'] as Map?) ?? const {}),
      ),
      state: SessionState.fromJson(
        Map<String, Object?>.from((j['session_state'] as Map?) ?? const {}),
      ),
    );
  }

  Future<Map<String, Object?>> syncBatch(Map<String, Object?> batch) =>
      _postJson('sync/batch', batch, timeout: const Duration(seconds: 120));

  Future<void> forget({
    List<String> eventIds = const [],
    List<String> signalIds = const [],
  }) async {
    await _postJsonNoBody('sync/forget', {
      'event_ids': eventIds,
      'signal_ids': signalIds,
    });
  }

  Future<void> wipeCloud() async {
    try {
      final res = await _http
          .delete(_uri('sync/all'), headers: await _headers())
          .timeout(const Duration(seconds: 60));
      if (res.statusCode >= 300) _fail(res, utf8.decode(res.bodyBytes));
    } on TimeoutException {
      throw const ApiException('The service took too long to answer.', 0);
    } on http.ClientException {
      throw const ApiException('Could not reach the service.', 0);
    }
  }

  Future<void> _postJsonNoBody(String path, Object body) async {
    try {
      final res = await _http
          .post(_uri(path), headers: await _headers(), body: jsonEncode(body))
          .timeout(const Duration(seconds: 60));
      if (res.statusCode >= 300) _fail(res, utf8.decode(res.bodyBytes));
    } on TimeoutException {
      throw const ApiException('The service took too long to answer.', 0);
    } on http.ClientException {
      throw const ApiException('Could not reach the service.', 0);
    }
  }

  void close() => _http.close();
}
