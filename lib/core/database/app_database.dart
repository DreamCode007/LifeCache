import 'package:sqflite_sqlcipher/sqflite.dart';

import 'key_store.dart';
import 'schema.dart';

/// Encrypted SQLite (SQLCipher). Opening requires the passphrase held by [KeyStore].
class AppDatabase {
  AppDatabase._(this.db, this.keys);

  final Database db;
  final KeyStore keys;

  static Future<AppDatabase> open({KeyStore? keyStore, String name = 'lifecache.db'}) async {
    final keys = keyStore ?? KeyStore();
    final password = await keys.databaseKey();
    final dir = await getDatabasesPath();
    final db = await openDatabase(
      '$dir/$name',
      password: password,
      version: Schema.version,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, version) async {
        final batch = db.batch();
        for (final sql in Schema.create) {
          batch.execute(sql);
        }
        await batch.commit(noResult: true);
      },
    );
    return AppDatabase._(db, keys);
  }

  /// Delete every row of every table. Used by "Wipe everything".
  Future<void> wipe() async {
    await db.transaction((txn) async {
      for (final t in Schema.allTables) {
        await txn.delete(t);
      }
    });
    await db.execute('VACUUM');
  }

  Future<void> close() => db.close();
}
