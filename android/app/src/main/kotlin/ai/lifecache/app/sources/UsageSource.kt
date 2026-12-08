package ai.lifecache.app.sources

import ai.lifecache.app.usage.RawUsageEvent
import ai.lifecache.app.usage.UsageSessionizer
import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.os.Build

/**
 * Foreground app sessions from UsageStatsManager (needs the special "usage access" setting).
 * Launchers, the system UI and this app itself are excluded.
 */
class UsageSource(private val context: Context) {

    fun query(sinceMs: Long, untilMs: Long): List<Map<String, Any?>> {
        val manager = context.getSystemService(Context.USAGE_STATS_SERVICE) as? UsageStatsManager ?: return emptyList()
        val events = manager.queryEvents(sinceMs, untilMs) ?: return emptyList()
        val raw = ArrayList<RawUsageEvent>()
        val e = UsageEvents.Event()
        while (events.hasNextEvent()) {
            events.getNextEvent(e)
            val pkg = e.packageName ?: continue
            // 1 = resumed / moved to foreground, 2 = paused / moved to background.
            if (e.eventType == UsageSessionizer.EVENT_RESUMED || e.eventType == UsageSessionizer.EVENT_PAUSED) {
                raw += RawUsageEvent(pkg, e.eventType, e.timeStamp)
            }
        }
        val excluded = excludedPackages()
        val labels = HashMap<String, AppInfo>()
        val out = ArrayList<Map<String, Any?>>()
        for (s in UsageSessionizer.sessionize(raw)) {
            if (s.pkg in excluded) continue
            val info = labels.getOrPut(s.pkg) { describe(s.pkg) }
            val row = HashMap<String, Any?>()
            row["packageName"] = s.pkg
            row["appName"] = info.name
            if (info.category != null) row["category"] = info.category
            row["startMs"] = s.startMs
            row["endMs"] = s.endMs
            out += row
            if (out.size >= MAX_ROWS) break
        }
        return out
    }

    private class AppInfo(val name: String, val category: String?)

    private fun excludedPackages(): Set<String> {
        val set = HashSet<String>()
        set += context.packageName
        set += "com.android.systemui"
        val home = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME)
        val resolved = context.packageManager.queryIntentActivities(home, 0)
        for (r in resolved) r.activityInfo?.packageName?.let { set += it }
        return set
    }

    private fun describe(pkg: String): AppInfo {
        val pm = context.packageManager
        return try {
            val info = pm.getApplicationInfo(pkg, 0)
            val name = pm.getApplicationLabel(info).toString().ifBlank { pkg }
            AppInfo(name, categoryOf(pkg, info))
        } catch (e: PackageManager.NameNotFoundException) {
            // Without package visibility (or after uninstall) fall back to the package name.
            AppInfo(pkg, if (pkg in PRESENTATION_PACKAGES) "presentation" else null)
        }
    }

    private fun categoryOf(pkg: String, info: ApplicationInfo): String? {
        if (pkg in PRESENTATION_PACKAGES) return "presentation"
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return null
        return when (info.category) {
            ApplicationInfo.CATEGORY_GAME -> "game"
            ApplicationInfo.CATEGORY_AUDIO -> "audio"
            ApplicationInfo.CATEGORY_VIDEO -> "video"
            ApplicationInfo.CATEGORY_IMAGE -> "image"
            ApplicationInfo.CATEGORY_SOCIAL -> "social"
            ApplicationInfo.CATEGORY_NEWS -> "news"
            ApplicationInfo.CATEGORY_MAPS -> "maps"
            ApplicationInfo.CATEGORY_PRODUCTIVITY -> "productivity"
            else -> null
        }
    }

    companion object {
        const val MAX_ROWS = 1500

        /** Slide editors. The app turns the "presentation" category into "Opened presentation". */
        val PRESENTATION_PACKAGES: Set<String> = setOf(
            "com.google.android.apps.docs.editors.slides",
            "com.microsoft.office.powerpoint",
            "com.apple.keynote",
        )
    }
}
