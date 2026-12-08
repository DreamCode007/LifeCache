package ai.lifecache.app.platform

/** The data sources of the app. `wire` is the string used on the Dart side. */
enum class Source(val wire: String) {
    PHOTO("photo"),
    LOCATION("location"),
    CALENDAR("calendar"),
    AUDIO("audio"),
    USAGE("usage"),
    HEALTH("health");

    companion object {
        fun fromWire(s: String?): Source? = entries.firstOrNull { it.wire == s }
    }
}

/**
 * Which Android permissions each source needs on a given API level. Pure (permission names are string
 * literals), so it is unit-tested without Android.
 *
 * `required` decides whether the source counts as granted. `optional` is requested in the same dialog
 * but its denial never blocks the source: photos still work without media-location (just no GPS),
 * location still works without notification permission (the recorder runs, quietly).
 */
object SourcePermissions {
    private const val READ_MEDIA_IMAGES = "android.permission.READ_MEDIA_IMAGES"
    private const val READ_MEDIA_AUDIO = "android.permission.READ_MEDIA_AUDIO"
    private const val READ_EXTERNAL_STORAGE = "android.permission.READ_EXTERNAL_STORAGE"
    private const val ACCESS_MEDIA_LOCATION = "android.permission.ACCESS_MEDIA_LOCATION"
    private const val READ_CALENDAR = "android.permission.READ_CALENDAR"
    private const val ACCESS_FINE_LOCATION = "android.permission.ACCESS_FINE_LOCATION"
    private const val ACCESS_COARSE_LOCATION = "android.permission.ACCESS_COARSE_LOCATION"
    private const val POST_NOTIFICATIONS = "android.permission.POST_NOTIFICATIONS"

    const val API_Q = 29
    const val API_TIRAMISU = 33

    fun required(source: Source, sdk: Int): List<String> = when (source) {
        Source.PHOTO -> listOf(if (sdk >= API_TIRAMISU) READ_MEDIA_IMAGES else READ_EXTERNAL_STORAGE)
        Source.AUDIO -> listOf(if (sdk >= API_TIRAMISU) READ_MEDIA_AUDIO else READ_EXTERNAL_STORAGE)
        Source.CALENDAR -> listOf(READ_CALENDAR)
        Source.LOCATION -> listOf(ACCESS_FINE_LOCATION)
        Source.USAGE, Source.HEALTH -> emptyList()
    }

    fun optional(source: Source, sdk: Int): List<String> = when (source) {
        Source.PHOTO -> if (sdk >= API_Q) listOf(ACCESS_MEDIA_LOCATION) else emptyList()
        Source.LOCATION -> buildList {
            add(ACCESS_COARSE_LOCATION)
            if (sdk >= API_TIRAMISU) add(POST_NOTIFICATIONS)
        }
        else -> emptyList()
    }

    /** Everything to put in one `requestPermissions` call. */
    fun toRequest(source: Source, sdk: Int): List<String> = required(source, sdk) + optional(source, sdk)

    /**
     * Status string for the Dart side.
     *
     * - `granted`: every required permission is granted.
     * - `permanently_denied`: asked before, still not granted, and the system will not show the prompt
     *   again (no rationale is offered for any denied permission; pass only the denied ones).
     * - `denied`: otherwise (never asked, or asked once and the prompt can be shown again).
     */
    fun classify(requiredGranted: List<Boolean>, requestedBefore: Boolean, rationaleForDenied: List<Boolean>): String {
        if (requiredGranted.all { it }) return "granted"
        if (requestedBefore && rationaleForDenied.none { it }) return "permanently_denied"
        return "denied"
    }
}
