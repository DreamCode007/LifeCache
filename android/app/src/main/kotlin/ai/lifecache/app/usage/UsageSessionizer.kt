package ai.lifecache.app.usage

/** A foreground/background transition for one app, as reported by UsageStatsManager. */
data class RawUsageEvent(val pkg: String, val type: Int, val tMs: Long)

/** One foreground session of one app. */
data class UsageSession(val pkg: String, val startMs: Long, val endMs: Long)

/**
 * Builds foreground sessions from raw usage events.
 *
 * Type 1 is "resumed / moved to foreground" and type 2 is "paused / moved to background"; these values
 * are identical for the modern `ACTIVITY_RESUMED/PAUSED` and the older `MOVE_TO_FOREGROUND/BACKGROUND`.
 *
 * Rules: a pause with no known start is ignored; a session still open at the end of the data is dropped
 * (it will be read once it closes); two sessions of the same app less than [MERGE_GAP_MS] apart are one
 * (activity transitions inside an app); sessions shorter than [MIN_SESSION_MS] are dropped.
 */
object UsageSessionizer {
    const val EVENT_RESUMED = 1
    const val EVENT_PAUSED = 2
    const val MERGE_GAP_MS = 60_000L
    const val MIN_SESSION_MS = 10_000L

    fun sessionize(events: List<RawUsageEvent>): List<UsageSession> {
        val open = HashMap<String, Long>()
        val closed = ArrayList<UsageSession>()
        for (e in events.sortedBy { it.tMs }) {
            when (e.type) {
                EVENT_RESUMED -> if (!open.containsKey(e.pkg)) open[e.pkg] = e.tMs
                EVENT_PAUSED -> {
                    val start = open.remove(e.pkg)
                    if (start != null && e.tMs >= start) closed += UsageSession(e.pkg, start, e.tMs)
                }
            }
        }
        val merged = ArrayList<UsageSession>()
        for ((_, list) in closed.groupBy { it.pkg }) {
            var cur: UsageSession? = null
            for (s in list.sortedBy { it.startMs }) {
                val c = cur
                cur = if (c != null && s.startMs - c.endMs <= MERGE_GAP_MS) {
                    UsageSession(c.pkg, c.startMs, maxOf(c.endMs, s.endMs))
                } else {
                    if (c != null) merged += c
                    s
                }
            }
            if (cur != null) merged += cur
        }
        return merged
            .filter { it.endMs - it.startMs >= MIN_SESSION_MS }
            .sortedWith(compareBy({ it.startMs }, { it.pkg }))
    }
}
