import 'package:sqflite_sqlcipher/sqflite.dart';

import '../core/database/app_database.dart';
import '../core/models/enums.dart';
import '../core/models/graph.dart';
import '../core/models/signal.dart';
import '../core/utils/time_utils.dart';
import '../pipeline/draft.dart';

/// Reads and writes the experience graph. Signals are immutable evidence; events, links,
/// inferences and contradictions are derived and replaced per day.
class GraphRepository {
  GraphRepository(this._store);

  final AppDatabase _store;
  Database get _db => _store.db;

  static const int _chunk = 400;

  static List<List<T>> _chunks<T>(List<T> items) => [
        for (var i = 0; i < items.length; i += _chunk) items.sublist(i, i + _chunk > items.length ? items.length : i + _chunk),
      ];

  static String _marks(int n) => List.filled(n, '?').join(',');

  // ------------------------------------------------------------------ signals

  /// Insert signals idempotently (same content hash = same signal). Forgotten signals are skipped.
  /// Returns how many rows were actually added.
  Future<int> insertSignals(List<Signal> signals) async {
    if (signals.isEmpty) return 0;
    final before = await countSignals();
    final hashes = [for (final s in signals) s.contentHash];
    final forgotten = <String>{};
    for (final part in _chunks(hashes)) {
      final rows = await _db.rawQuery('SELECT content_hash FROM tombstone WHERE content_hash IN (${_marks(part.length)})', part);
      for (final r in rows) {
        forgotten.add(r['content_hash']! as String);
      }
    }
    final batch = _db.batch();
    for (final s in signals) {
      if (forgotten.contains(s.contentHash)) continue;
      batch.insert('signal', s.toDb(), conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    await batch.commit(noResult: true);
    return await countSignals() - before;
  }

  Future<int> countSignals() async {
    final r = await _db.rawQuery('SELECT COUNT(*) AS n FROM signal WHERE source != ?', [Sources.user]);
    return (r.first['n']! as num).toInt();
  }

  Future<Map<String, int>> countBySource() async {
    final rows = await _db.rawQuery('SELECT source, COUNT(*) AS n FROM signal WHERE source != ? GROUP BY source', [Sources.user]);
    return {for (final r in rows) r['source']! as String: (r['n']! as num).toInt()};
  }

  Future<List<Signal>> signalsOverlapping(int t0, int t1) async {
    final rows = await _db.query(
      'signal',
      where: 'source != ? AND t_end >= ? AND t_start < ?',
      whereArgs: [Sources.user, t0, t1],
      orderBy: 't_start ASC, id ASC',
    );
    return [for (final r in rows) Signal.fromDb(r)];
  }

  Future<List<Signal>> feedbackSignals() async {
    final rows = await _db.query('signal', where: 'source = ?', whereArgs: [Sources.user], orderBy: 't_start ASC, id ASC');
    return [for (final r in rows) Signal.fromDb(r)];
  }

  Future<Map<String, Signal>> signalsByIds(Iterable<String> ids) async {
    final out = <String, Signal>{};
    for (final part in _chunks(ids.toSet().toList())) {
      final rows = await _db.rawQuery('SELECT * FROM signal WHERE id IN (${_marks(part.length)})', part);
      for (final r in rows) {
        final s = Signal.fromDb(r);
        out[s.id] = s;
      }
    }
    return out;
  }

  // ------------------------------------------------------------------- graph

  /// Replace the derived rows of one day with a new pipeline result.
  Future<void> replaceWindow(int t0, int t1, ReconstructionResult r) async {
    final events = [for (final e in r.events) if (e.tStart >= t0 && e.tStart < t1) e];
    final ids = {for (final e in events) e.id};
    await _db.transaction((txn) async {
      await txn.delete('event', where: 't_start >= ? AND t_start < ?', whereArgs: [t0, t1]);
      final batch = txn.batch();
      for (final e in events) {
        batch.insert('event', e.toDb(), conflictAlgorithm: ConflictAlgorithm.replace);
      }
      for (final l in r.links) {
        if (ids.contains(l.eventId)) batch.insert('evidence_link', l.toDb(), conflictAlgorithm: ConflictAlgorithm.replace);
      }
      for (final i in r.inferences) {
        if (ids.contains(i.eventId)) batch.insert('inference', i.toDb(), conflictAlgorithm: ConflictAlgorithm.replace);
      }
      for (final c in r.contradictions) {
        if (ids.contains(c.eventId)) batch.insert('contradiction', c.toDb(), conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await batch.commit(noResult: true);
    });
  }

  Future<DayGraph> loadGraph(int t0, int t1) async {
    final eventRows = await _db.query(
      'event',
      where: 't_end >= ? AND t_start < ?',
      whereArgs: [t0, t1],
      orderBy: 't_start ASC, id ASC',
    );
    final events = [for (final r in eventRows) LifeEvent.fromDb(r)];
    final ids = [for (final e in events) e.id];
    final links = <EvidenceLink>[];
    final inferences = <Inference>[];
    final contradictions = <Contradiction>[];
    for (final part in _chunks(ids)) {
      final marks = _marks(part.length);
      for (final r in await _db.rawQuery('SELECT * FROM evidence_link WHERE event_id IN ($marks)', part)) {
        links.add(EvidenceLink.fromDb(r));
      }
      for (final r in await _db.rawQuery('SELECT * FROM inference WHERE event_id IN ($marks)', part)) {
        inferences.add(Inference.fromDb(r));
      }
      for (final r in await _db.rawQuery('SELECT * FROM contradiction WHERE event_id IN ($marks)', part)) {
        contradictions.add(Contradiction.fromDb(r));
      }
    }
    final signals = await signalsByIds([
      for (final l in links) l.signalId,
      for (final i in inferences) ...i.premiseSignalIds,
      for (final c in contradictions) ...[if (c.signalIdA != null) c.signalIdA!, if (c.signalIdB != null) c.signalIdB!],
    ]);
    return DayGraph(events: events, links: links, signals: signals, inferences: inferences, contradictions: contradictions);
  }

  Future<LifeEvent?> eventById(String id) async {
    final rows = await _db.query('event', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : LifeEvent.fromDb(rows.first);
  }

  /// The graph around one event: the event, its parent visit and everything that cites it.
  Future<DayGraph> loadAround(LifeEvent e) => loadGraph(e.tStart - 1, e.tEnd + 1);

  /// Local-day starts (epoch seconds) that have at least one event, newest first.
  Future<List<int>> daysWithEvents() async {
    final rows = await _db.rawQuery('SELECT t_start FROM event ORDER BY t_start DESC');
    final seen = <int>{};
    final out = <int>[];
    for (final r in rows) {
      final d = TimeUtils.dayStart(TimeUtils.toDate((r['t_start']! as num).toInt()));
      final e = TimeUtils.toEpoch(d);
      if (seen.add(e)) out.add(e);
    }
    return out;
  }

  // ------------------------------------------------------------- privacy ops

  Future<void> _tombstone(DatabaseExecutor ex, List<String> hashes) async {
    final now = TimeUtils.nowEpoch();
    final batch = ex.batch();
    for (final h in hashes) {
      batch.insert('tombstone', {'content_hash': h, 't': now}, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    await batch.commit(noResult: true);
  }

  /// Forget one event: delete the evidence behind it (and keep it from coming back).
  /// Returns the day-start epochs that must be rebuilt.
  Future<Set<int>> forgetEvent(String eventId) async {
    final rows = await _db.rawQuery(
      'SELECT s.id AS id, s.content_hash AS h, s.t_start AS t FROM evidence_link l JOIN signal s ON s.id = l.signal_id '
      'WHERE l.event_id = ? AND s.source != ?',
      [eventId, Sources.user],
    );
    final evRows = await _db.query('event', columns: ['t_start'], where: 'id = ?', whereArgs: [eventId]);
    final days = <int>{
      for (final r in rows) TimeUtils.toEpoch(TimeUtils.dayStart(TimeUtils.toDate((r['t']! as num).toInt()))),
      for (final r in evRows) TimeUtils.toEpoch(TimeUtils.dayStart(TimeUtils.toDate((r['t_start']! as num).toInt()))),
    };
    await _db.transaction((txn) async {
      await _tombstone(txn, [for (final r in rows) r['h']! as String]);
      for (final r in rows) {
        await txn.delete('signal', where: 'id = ?', whereArgs: [r['id']]);
      }
      await txn.delete('event', where: 'id = ?', whereArgs: [eventId]);
      await txn.delete('memory_fact', where: 'provenance_event_ids LIKE ?', whereArgs: ['%"$eventId"%']);
      await txn.delete('journal_entry', where: 'event_id = ?', whereArgs: [eventId]);
    });
    return days;
  }

  /// Forget a whole local day.
  Future<void> forgetDay(int t0, int t1) async {
    final rows = await _db.query(
      'signal',
      columns: ['content_hash'],
      where: 'source != ? AND t_start >= ? AND t_start < ?',
      whereArgs: [Sources.user, t0, t1],
    );
    await _db.transaction((txn) async {
      await _tombstone(txn, [for (final r in rows) r['content_hash']! as String]);
      await txn.delete('signal', where: 'source != ? AND t_start >= ? AND t_start < ?', whereArgs: [Sources.user, t0, t1]);
      await txn.delete('event', where: 't_start >= ? AND t_start < ?', whereArgs: [t0, t1]);
      await txn.delete('journal_entry', where: 't >= ? AND t < ?', whereArgs: [t0, t1]);
    });
  }

  /// Forget everything one source ever contributed. Returns affected day starts.
  Future<Set<int>> forgetSource(String source) async {
    final rows = await _db.query('signal', columns: ['t_start'], where: 'source = ?', whereArgs: [source]);
    final days = {
      for (final r in rows) TimeUtils.toEpoch(TimeUtils.dayStart(TimeUtils.toDate((r['t_start']! as num).toInt()))),
    };
    await _db.delete('signal', where: 'source = ?', whereArgs: [source]);
    return days;
  }

  /// Remove all demo signals. Returns affected day starts.
  Future<Set<int>> forgetDemo() async {
    final rows = await _db.query('signal', columns: ['t_start'], where: 'payload_json LIKE ?', whereArgs: ['%"demo":true%']);
    final days = {
      for (final r in rows) TimeUtils.toEpoch(TimeUtils.dayStart(TimeUtils.toDate((r['t_start']! as num).toInt()))),
    };
    await _db.delete('signal', where: 'payload_json LIKE ?', whereArgs: ['%"demo":true%']);
    await _db.delete('memory_fact', where: 'user_confirmed = 0');
    return days;
  }

  Future<bool> hasAnyData() async {
    final r = await _db.rawQuery('SELECT COUNT(*) AS n FROM event');
    return (r.first['n']! as num).toInt() > 0;
  }

  /// Everything, labelled by provenance, as a JSON-ready map (the "Export" feature).
  Future<Map<String, Object?>> exportAll() async {
    Future<List<Map<String, Object?>>> all(String table) async => [
          for (final r in await _db.query(table)) Map<String, Object?>.from(r)..remove('embedding'),
        ];
    return {
      'exported_at': TimeUtils.nowEpoch(),
      'note': 'Signals are raw evidence. Events, links, inferences and contradictions are derived. '
          'Inferences are labelled inferred; user_confirmed means you said so.',
      'signals': await all('signal'),
      'events': await all('event'),
      'evidence_links': await all('evidence_link'),
      'inferences': await all('inference'),
      'contradictions': await all('contradiction'),
      'memory_facts': await all('memory_fact'),
      'journal_entries': await all('journal_entry'),
    };
  }
}
