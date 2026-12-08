package ai.lifecache.app.sources

import android.content.ContentResolver
import android.content.ContentUris
import android.os.Build
import android.provider.MediaStore

/**
 * Finds voice recordings in MediaStore (folders named like "Recordings", "Voice" or "recorder"). A
 * recording is reported as an interval ending when the file was added. No transcript is produced here;
 * the app treats it as a plain voice note.
 */
class AudioSource(private val resolver: ContentResolver) {

    @Suppress("DEPRECATION")
    fun query(sinceMs: Long, untilMs: Long): List<Map<String, Any?>> {
        val collection = MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
        // RELATIVE_PATH exists from API 29; before that the file path column is used.
        val pathColumn = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) MediaStore.Audio.Media.RELATIVE_PATH else MediaStore.Audio.Media.DATA
        val projection = arrayOf(
            MediaStore.Audio.Media._ID,
            MediaStore.Audio.Media.DATE_ADDED,
            MediaStore.Audio.Media.DURATION,
        )
        val selection = "($pathColumn LIKE ? OR $pathColumn LIKE ? OR $pathColumn LIKE ?) AND " +
            "${MediaStore.Audio.Media.DATE_ADDED} >= ? AND ${MediaStore.Audio.Media.DATE_ADDED} < ?"
        val args = arrayOf(
            "%Recordings%",
            "%Voice%",
            "%recorder%",
            (sinceMs / 1000).toString(),
            (untilMs / 1000).toString(),
        )
        val out = ArrayList<Map<String, Any?>>()
        resolver.query(collection, projection, selection, args, "${MediaStore.Audio.Media.DATE_ADDED} ASC")?.use { c ->
            val iId = c.getColumnIndexOrThrow(MediaStore.Audio.Media._ID)
            val iAdded = c.getColumnIndexOrThrow(MediaStore.Audio.Media.DATE_ADDED)
            val iDuration = c.getColumnIndexOrThrow(MediaStore.Audio.Media.DURATION)
            while (c.moveToNext() && out.size < MAX_ROWS) {
                val duration = if (c.isNull(iDuration)) 0L else c.getLong(iDuration)
                if (duration < MIN_DURATION_MS) continue
                val endMs = c.getLong(iAdded) * 1000
                if (endMs <= 0) continue
                val id = c.getLong(iId)
                out += mapOf(
                    "id" to id.toString(),
                    "startMs" to (endMs - duration),
                    "endMs" to endMs,
                    "uri" to ContentUris.withAppendedId(collection, id).toString(),
                )
            }
        }
        return out
    }

    companion object {
        const val MAX_ROWS = 500
        const val MIN_DURATION_MS = 1_000L
    }
}
