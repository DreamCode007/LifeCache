package ai.lifecache.app.location

import android.content.ContentValues
import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper

/**
 * A small private buffer of location fixes. Android keeps no readable location history for apps, so the
 * recorder service writes fixes here and [LocationSource] derives stay points from them.
 *
 * The file lives in the app's private storage and is purged after [RETENTION_MS], when the person turns
 * the Location source off, and when they wipe everything.
 */
class FixStore(context: Context) : SQLiteOpenHelper(context.applicationContext, DB_NAME, null, DB_VERSION) {

    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL(
            "CREATE TABLE fixes (" +
                "t_ms INTEGER PRIMARY KEY, " +
                "lat REAL NOT NULL, " +
                "lon REAL NOT NULL, " +
                "acc REAL NOT NULL)",
        )
    }

    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) {
        // Version 1 is the only schema so far.
    }

    /** Insert a fix. A second fix with the same millisecond timestamp is ignored. */
    @Synchronized
    fun insert(fix: Fix) {
        val values = ContentValues().apply {
            put("t_ms", fix.tMs)
            put("lat", fix.lat)
            put("lon", fix.lon)
            put("acc", fix.accuracyM)
        }
        writableDatabase.insertWithOnConflict("fixes", null, values, SQLiteDatabase.CONFLICT_IGNORE)
    }

    /** Every retained fix, oldest first. */
    @Synchronized
    fun all(): List<Fix> {
        val out = ArrayList<Fix>()
        readableDatabase.query("fixes", arrayOf("t_ms", "lat", "lon", "acc"), null, null, null, null, "t_ms ASC").use { c ->
            while (c.moveToNext()) {
                out += Fix(c.getLong(0), c.getDouble(1), c.getDouble(2), c.getDouble(3))
            }
        }
        return out
    }

    @Synchronized
    fun purgeOlderThan(cutoffMs: Long) {
        writableDatabase.delete("fixes", "t_ms < ?", arrayOf(cutoffMs.toString()))
    }

    @Synchronized
    fun purgeAll() {
        writableDatabase.delete("fixes", null, null)
    }

    companion object {
        const val DB_NAME = "lifecache_fixes.db"
        const val DB_VERSION = 1

        /** Thirty days of history is enough for stable stay starts and small enough to stay cheap. */
        const val RETENTION_MS = 30L * 24 * 60 * 60 * 1000
    }
}
