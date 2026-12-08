package ai.lifecache.app.sources

import android.content.ContentResolver
import android.content.ContentUris
import android.provider.CalendarContract

/**
 * Reads calendar instances (recurring events are expanded) that overlap a window. All-day events,
 * cancelled events and entries without a title are skipped: they cannot anchor a moment in time.
 * Calendars carry a place name but no coordinates, so none is reported.
 */
class CalendarSource(private val resolver: ContentResolver) {

    fun query(sinceMs: Long, untilMs: Long): List<Map<String, Any?>> {
        val builder = CalendarContract.Instances.CONTENT_URI.buildUpon()
        ContentUris.appendId(builder, sinceMs)
        ContentUris.appendId(builder, untilMs)
        val projection = arrayOf(
            CalendarContract.Instances.EVENT_ID,
            CalendarContract.Instances.BEGIN,
            CalendarContract.Instances.END,
            CalendarContract.Instances.TITLE,
            CalendarContract.Instances.EVENT_LOCATION,
            CalendarContract.Instances.ALL_DAY,
            CalendarContract.Instances.STATUS,
        )
        val out = ArrayList<Map<String, Any?>>()
        resolver.query(builder.build(), projection, null, null, "${CalendarContract.Instances.BEGIN} ASC")?.use { c ->
            val iEvent = c.getColumnIndexOrThrow(CalendarContract.Instances.EVENT_ID)
            val iBegin = c.getColumnIndexOrThrow(CalendarContract.Instances.BEGIN)
            val iEnd = c.getColumnIndexOrThrow(CalendarContract.Instances.END)
            val iTitle = c.getColumnIndexOrThrow(CalendarContract.Instances.TITLE)
            val iLoc = c.getColumnIndexOrThrow(CalendarContract.Instances.EVENT_LOCATION)
            val iAllDay = c.getColumnIndexOrThrow(CalendarContract.Instances.ALL_DAY)
            val iStatus = c.getColumnIndexOrThrow(CalendarContract.Instances.STATUS)
            while (c.moveToNext() && out.size < MAX_ROWS) {
                if (c.getInt(iAllDay) == 1) continue
                if (!c.isNull(iStatus) && c.getInt(iStatus) == CalendarContract.Events.STATUS_CANCELED) continue
                val title = c.getString(iTitle)?.trim().orEmpty()
                if (title.isEmpty()) continue
                val begin = c.getLong(iBegin)
                val end = c.getLong(iEnd)
                if (end < begin) continue
                val row = HashMap<String, Any?>()
                // Recurring events share an event id, so the instance start makes the key unique.
                row["id"] = "${c.getLong(iEvent)}@$begin"
                row["title"] = title
                row["startMs"] = begin
                row["endMs"] = end
                val location = c.getString(iLoc)?.trim()
                if (!location.isNullOrEmpty()) row["location"] = location
                out += row
            }
        }
        return out
    }

    companion object {
        const val MAX_ROWS = 1000
    }
}
