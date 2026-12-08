package ai.lifecache.app.sources

import ai.lifecache.app.ocr.OcrEngine
import android.content.ContentResolver
import android.content.ContentUris
import android.media.ExifInterface
import android.net.Uri
import android.os.Build
import android.provider.MediaStore

/**
 * Reads photo metadata from MediaStore: capture time, modified time, GPS (from the original file's EXIF
 * when the media-location permission is held) and whether it is a screenshot. Pixels are never copied
 * or uploaded.
 */
class PhotoSource(
    private val resolver: ContentResolver,
    private val ocr: OcrEngine,
) {
    fun query(sinceMs: Long, untilMs: Long, canReadLocation: Boolean): List<Map<String, Any?>> {
        val collection = MediaStore.Images.Media.EXTERNAL_CONTENT_URI
        val taken = MediaStore.Images.Media.DATE_TAKEN
        val added = MediaStore.Images.Media.DATE_ADDED
        val projection = arrayOf(
            MediaStore.Images.Media._ID,
            MediaStore.Images.Media.DISPLAY_NAME,
            taken,
            added,
            MediaStore.Images.Media.DATE_MODIFIED,
            MediaStore.Images.Media.BUCKET_DISPLAY_NAME,
        )
        // Photos with a capture time use it; the few without fall back to when they were added.
        val selection = "($taken >= ? AND $taken < ?) OR " +
            "(($taken IS NULL OR $taken = 0) AND $added >= ? AND $added < ?)"
        val args = arrayOf(
            sinceMs.toString(),
            untilMs.toString(),
            (sinceMs / 1000).toString(),
            (untilMs / 1000).toString(),
        )
        val out = ArrayList<Map<String, Any?>>()
        resolver.query(collection, projection, selection, args, "$taken ASC, ${MediaStore.Images.Media._ID} ASC")?.use { c ->
            val iId = c.getColumnIndexOrThrow(MediaStore.Images.Media._ID)
            val iName = c.getColumnIndexOrThrow(MediaStore.Images.Media.DISPLAY_NAME)
            val iTaken = c.getColumnIndexOrThrow(taken)
            val iAdded = c.getColumnIndexOrThrow(added)
            val iModified = c.getColumnIndexOrThrow(MediaStore.Images.Media.DATE_MODIFIED)
            val iBucket = c.getColumnIndexOrThrow(MediaStore.Images.Media.BUCKET_DISPLAY_NAME)
            while (c.moveToNext() && out.size < MAX_ROWS) {
                val id = c.getLong(iId)
                val takenMs = c.getLong(iTaken).takeIf { it > 0 } ?: (c.getLong(iAdded) * 1000)
                if (takenMs <= 0) continue
                val modifiedMs = c.getLong(iModified) * 1000
                val name = c.getString(iName).orEmpty()
                val bucket = c.getString(iBucket).orEmpty()
                val isScreenshot = bucket.equals("Screenshots", ignoreCase = true) || name.startsWith("Screenshot", ignoreCase = true)
                val uri = ContentUris.withAppendedId(collection, id)

                val row = HashMap<String, Any?>()
                row["id"] = id.toString()
                row["takenMs"] = takenMs
                if (modifiedMs > 0) row["modifiedMs"] = modifiedMs
                row["isScreenshot"] = isScreenshot
                row["uri"] = uri.toString()
                if (isScreenshot) {
                    val text = ocr.recognize(resolver, uri)
                    if (!text.isNullOrBlank()) row["ocrText"] = text.take(MAX_OCR_CHARS)
                } else if (canReadLocation) {
                    readGps(uri)?.let { (lat, lon) ->
                        row["lat"] = lat
                        row["lon"] = lon
                    }
                }
                out += row
            }
        }
        return out
    }

    /** GPS from the original file's EXIF. Returns null when absent or unreadable. */
    private fun readGps(uri: Uri): Pair<Double, Double>? {
        return try {
            val source = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) MediaStore.setRequireOriginal(uri) else uri
            resolver.openInputStream(source)?.use { stream ->
                val exif = ExifInterface(stream)
                val out = FloatArray(2)
                if (exif.getLatLong(out) && !(out[0] == 0f && out[1] == 0f)) {
                    Pair(out[0].toDouble(), out[1].toDouble())
                } else {
                    null
                }
            }
        } catch (e: UnsupportedOperationException) {
            null // the media-location permission is missing
        } catch (e: SecurityException) {
            null
        } catch (e: java.io.IOException) {
            null
        } catch (e: IllegalArgumentException) {
            null
        }
    }

    companion object {
        const val MAX_ROWS = 2000
        const val MAX_OCR_CHARS = 500
    }
}
