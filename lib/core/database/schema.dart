/// On-device graph schema (SQLCipher). Mirrors the cloud schema in `backend/supabase/schema.sql`.
abstract final class Schema {
  static const int version = 1;

  static const List<String> create = [
    '''
CREATE TABLE signal (
  id TEXT PRIMARY KEY,
  source TEXT NOT NULL,
  kind TEXT NOT NULL,
  t_start INTEGER NOT NULL,
  t_end INTEGER NOT NULL,
  t_sigma_s REAL NOT NULL,
  lat REAL, lon REAL, loc_sigma_m REAL,
  text_content TEXT,
  payload_json TEXT,
  uri TEXT,
  content_hash TEXT NOT NULL UNIQUE,
  embedding BLOB,
  ingested_at INTEGER NOT NULL
)''',
    'CREATE INDEX idx_signal_t ON signal (t_start)',
    'CREATE INDEX idx_signal_source ON signal (source)',
    '''
CREATE TABLE event (
  id TEXT PRIMARY KEY,
  label TEXT NOT NULL,
  kind TEXT NOT NULL,
  t_start INTEGER NOT NULL,
  t_end INTEGER NOT NULL,
  place_id TEXT,
  confidence REAL NOT NULL,
  status TEXT NOT NULL,
  user_state TEXT,
  parent_id TEXT,
  updated_at INTEGER NOT NULL
)''',
    'CREATE INDEX idx_event_t ON event (t_start)',
    '''
CREATE TABLE evidence_link (
  event_id TEXT NOT NULL REFERENCES event(id) ON DELETE CASCADE,
  signal_id TEXT NOT NULL REFERENCES signal(id) ON DELETE CASCADE,
  role TEXT NOT NULL,
  weight REAL NOT NULL,
  PRIMARY KEY (event_id, signal_id)
)''',
    'CREATE INDEX idx_link_signal ON evidence_link (signal_id)',
    '''
CREATE TABLE inference (
  id TEXT PRIMARY KEY,
  event_id TEXT NOT NULL REFERENCES event(id) ON DELETE CASCADE,
  kind TEXT NOT NULL,
  statement TEXT NOT NULL,
  rule_id TEXT NOT NULL,
  premise_signal_ids TEXT NOT NULL,
  premise_event_ids TEXT NOT NULL,
  confidence REAL NOT NULL,
  status TEXT NOT NULL,
  t_start INTEGER NOT NULL DEFAULT 0,
  t_end INTEGER NOT NULL DEFAULT 0
)''',
    '''
CREATE TABLE contradiction (
  id TEXT PRIMARY KEY,
  event_id TEXT NOT NULL REFERENCES event(id) ON DELETE CASCADE,
  type TEXT NOT NULL,
  claim_a TEXT NOT NULL,
  claim_b TEXT NOT NULL,
  severity REAL NOT NULL,
  resolution TEXT,
  resolved_by TEXT,
  note TEXT
)''',
    '''
CREATE TABLE memory_fact (
  id TEXT PRIMARY KEY,
  subject TEXT NOT NULL,
  predicate TEXT NOT NULL,
  object TEXT NOT NULL,
  confidence REAL NOT NULL,
  provenance_event_ids TEXT NOT NULL,
  user_confirmed INTEGER NOT NULL DEFAULT 0,
  updated_at INTEGER NOT NULL
)''',
    '''
CREATE TABLE journal_entry (
  id TEXT PRIMARY KEY,
  t INTEGER NOT NULL,
  event_id TEXT,
  text TEXT NOT NULL,
  mood TEXT,
  audio_uri TEXT,
  provenance TEXT NOT NULL DEFAULT 'self_reported'
)''',
    'CREATE INDEX idx_journal_t ON journal_entry (t)',
    'CREATE TABLE app_kv (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
    '''
CREATE TABLE audit_log (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  t INTEGER NOT NULL,
  tool TEXT NOT NULL,
  detail TEXT NOT NULL,
  event_ids TEXT NOT NULL
)''',
    // Hashes of forgotten signals, so a rescan can never bring them back.
    'CREATE TABLE tombstone (content_hash TEXT PRIMARY KEY, t INTEGER NOT NULL)',
  ];

  static const List<String> allTables = [
    'evidence_link',
    'inference',
    'contradiction',
    'event',
    'signal',
    'memory_fact',
    'journal_entry',
    'audit_log',
    'tombstone',
    'app_kv',
  ];
}
