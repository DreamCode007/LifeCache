package ai.lifecache.app.location

/** One stored location fix. Times are UTC epoch milliseconds. */
data class Fix(val tMs: Long, val lat: Double, val lon: Double, val accuracyM: Double)

/**
 * A place the person stayed: at least [StayPointDetector.MIN_DURATION_MS] with every fix inside
 * [StayPointDetector.RADIUS_M] of the first one. [closed] is true once the stay is known to be over.
 */
data class StayPoint(
    val startMs: Long,
    val endMs: Long,
    val lat: Double,
    val lon: Double,
    val radiusM: Double,
    val closed: Boolean,
)

data class Detection(
    /** All stay points found, including a still-open one at the end of the data. */
    val stayPoints: List<StayPoint>,
    /** Fixes outside any stay, thinned, plus the first fix after each stay (the departure fix). */
    val transitFixes: List<Fix>,
)

/**
 * Stay-point detection (Li et al.), the same algorithm the Dart engine uses for raw fixes:
 * anchor on a fix, extend while later fixes stay within 150 m of the anchor, and accept the group
 * when it spans at least ten minutes.
 *
 * Only a **closed** stay is safe to hand to the app, because an open stay's end keeps growing and
 * would otherwise be re-read with a different end every time. A stay is closed when a later fix lies
 * outside its radius, or when its last fix is older than [SETTLE_MS].
 */
object StayPointDetector {
    const val RADIUS_M = 150.0
    const val MIN_DURATION_MS = 10 * 60 * 1000L
    const val SETTLE_MS = 20 * 60 * 1000L
    const val TRANSIT_SPACING_MS = 60 * 1000L
    const val MIN_REPORTED_RADIUS_M = 12.0

    fun detect(rawFixes: List<Fix>, nowMs: Long): Detection {
        val fixes = rawFixes.sortedBy { it.tMs }
        val stays = ArrayList<StayPoint>()
        val inStay = BooleanArray(fixes.size)
        val departureIdx = HashSet<Int>()

        var i = 0
        val n = fixes.size
        while (i < n) {
            var j = i + 1
            while (j < n && GeoMath.haversineM(fixes[i].lat, fixes[i].lon, fixes[j].lat, fixes[j].lon) <= RADIUS_M) {
                j++
            }
            val last = j - 1
            if (last > i && fixes[last].tMs - fixes[i].tMs >= MIN_DURATION_MS) {
                val group = fixes.subList(i, j)
                val lat = group.sumOf { it.lat } / group.size
                val lon = group.sumOf { it.lon } / group.size
                var radius = 0.0
                for (f in group) radius = maxOf(radius, GeoMath.haversineM(lat, lon, f.lat, f.lon))
                val meanAccuracy = group.sumOf { it.accuracyM } / group.size
                val departed = j < n
                val settled = nowMs - fixes[last].tMs >= SETTLE_MS
                stays += StayPoint(
                    startMs = fixes[i].tMs,
                    endMs = fixes[last].tMs,
                    lat = lat,
                    lon = lon,
                    radiusM = maxOf(radius, meanAccuracy, MIN_REPORTED_RADIUS_M),
                    closed = departed || settled,
                )
                for (k in i until j) inStay[k] = true
                if (departed) departureIdx += j
                i = j
            } else {
                i++
            }
        }

        val transit = ArrayList<Fix>()
        var lastKept = Long.MIN_VALUE
        for (idx in fixes.indices) {
            if (inStay[idx]) continue
            val f = fixes[idx]
            val isDeparture = idx in departureIdx
            if (isDeparture || lastKept == Long.MIN_VALUE || f.tMs - lastKept >= TRANSIT_SPACING_MS) {
                transit += f
                lastKept = f.tMs
            }
        }
        return Detection(stays, transit)
    }
}
