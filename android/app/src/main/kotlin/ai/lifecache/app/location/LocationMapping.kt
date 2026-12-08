package ai.lifecache.app.location

/**
 * Turns native objects into the plain maps the Flutter side expects (see the channel contract in
 * `lib/ingestion/adapters/native_bridge.dart`). Only types the standard message codec supports are
 * used: Long, Double, String, Boolean, List, Map. Never Float. Null values are omitted.
 */
object LocationMapping {
    fun stayPoint(s: StayPoint): Map<String, Any?> = mapOf(
        "startMs" to s.startMs,
        "endMs" to s.endMs,
        "lat" to s.lat,
        "lon" to s.lon,
        "radiusM" to s.radiusM,
    )

    fun fix(f: Fix): Map<String, Any?> = mapOf(
        "tMs" to f.tMs,
        "lat" to f.lat,
        "lon" to f.lon,
        "accuracyM" to f.accuracyM,
    )
}

/**
 * Reads stay points and transit fixes from stored fixes. Detection always runs over the whole retained
 * history so a stay's start time is stable from one call to the next (the app derives the signal id
 * from it).
 */
class LocationSource(
    private val allFixes: () -> List<Fix>,
    private val nowMs: () -> Long = { System.currentTimeMillis() },
) {
    /** Closed stay points that overlap `[sinceMs, untilMs)`. */
    fun stayPoints(sinceMs: Long, untilMs: Long): List<Map<String, Any?>> {
        val detection = StayPointDetector.detect(allFixes(), nowMs())
        return detection.stayPoints
            .filter { it.closed && it.endMs >= sinceMs && it.startMs < untilMs }
            .map(LocationMapping::stayPoint)
    }

    /** Thinned fixes outside stays (plus departure fixes) inside the window, capped at [MAX_FIXES]. */
    fun fixes(sinceMs: Long, untilMs: Long): List<Map<String, Any?>> {
        val detection = StayPointDetector.detect(allFixes(), nowMs())
        return detection.transitFixes
            .filter { it.tMs in sinceMs until untilMs }
            .take(MAX_FIXES)
            .map(LocationMapping::fix)
    }

    companion object {
        const val MAX_FIXES = 500
    }
}
