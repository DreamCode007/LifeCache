import 'package:sqflite_sqlcipher/sqflite.dart';

import '../core/database/app_database.dart';
import '../core/models/graph.dart';
import '../core/utils/hash_utils.dart';
import '../core/utils/time_utils.dart';

class AuditEntry {
  const AuditEntry({required this.id, required this.t, required this.tool, required this.detail, required this.eventIds});
  final int id;
  final int t;
  final String tool;
  final String detail;
  final List<String> eventIds;
}

/// Memory facts, journal entries, key-value settings and the companion audit log.
class CompanionRepository {
  CompanionRepository(this._store);

  final AppDatabase _store;
  Database get _db => _store.db;

  // ------------------------------------------------------------------ memory

  Future<List<MemoryFact>> facts() async {
    final rows = await _db.query('memory_fact', orderBy: 'user_confirmed DESC, confidence DESC, id ASC');
    return [for (final r in rows) MemoryFact.fromDb(r)];
  }

  Future<void> upsertFacts(List<MemoryFact> facts) async {
    final batch = _db.batch();
    for (final f in facts) {
      batch.insert('memory_fact', f.toDb(), conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
  }

  /// Dismissed facts stay in the table (as -1) so they are never proposed again.
  Future<void> setFactState(String id, int state) async {
    await _db.update('memory_fact', {'user_confirmed': state, 'updated_at': TimeUtils.nowEpoch()}, where: 'id = ?', whereArgs: [id]);
  }

  Future<void> editFact(String id, String object) async {
    await _db.update(
      'memory_fact',
      {'object': object, 'user_confirmed': 1, 'updated_at': TimeUtils.nowEpoch()},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  // ----------------------------------------------------------------- journal

  Future<List<JournalEntry>> journal({int limit = 100}) async {
    final rows = await _db.query('journal_entry', orderBy: 't DESC', limit: limit);
    return [for (final r in rows) JournalEntry.fromDb(r)];
  }

  Future<void> addJournal(JournalEntry e) async {
    await _db.insert('journal_entry', e.toDb(), conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> deleteJournal(String id) async {
    await _db.delete('journal_entry', where: 'id = ?', whereArgs: [id]);
  }

  static String newJournalId(String text) => stableId('j', [text, '${DateTime.now().microsecondsSinceEpoch}']);

  // --------------------------------------------------------------------- kv

  Future<String?> getKv(String key) async {
    final rows = await _db.query('app_kv', where: 'key = ?', whereArgs: [key], limit: 1);
    return rows.isEmpty ? null : rows.first['value']! as String;
  }

  Future<void> setKv(String key, String value) async {
    await _db.insert('app_kv', {'key': key, 'value': value}, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> deleteKv(String key) async {
    await _db.delete('app_kv', where: 'key = ?', whereArgs: [key]);
  }

  Future<Map<String, String>> kvWithPrefix(String prefix) async {
    final rows = await _db.query('app_kv', where: 'key LIKE ?', whereArgs: ['$prefix%']);
    return {for (final r in rows) r['key']! as String: r['value']! as String};
  }

  // ------------------------------------------------------------------- audit

  /// Every read of the graph by the companion layer is logged: which tool, which events.
  Future<void> audit(String tool, String detail, List<String> eventIds) async {
    await _db.insert('audit_log', {
      't': TimeUtils.nowEpoch(),
      'tool': tool,
      'detail': detail,
      'event_ids': eventIds.take(50).join(','),
    });
  }

  Future<List<AuditEntry>> auditLog({int limit = 100}) async {
    final rows = await _db.query('audit_log', orderBy: 't DESC, id DESC', limit: limit);
    return [
      for (final r in rows)
        AuditEntry(
          id: (r['id']! as num).toInt(),
          t: (r['t']! as num).toInt(),
          tool: r['tool']! as String,
          detail: r['detail']! as String,
          eventIds: (r['event_ids']! as String).isEmpty ? const [] : (r['event_ids']! as String).split(','),
        ),
    ];
  }

  Future<void> clearAudit() async {
    await _db.delete('audit_log');
  }
}
