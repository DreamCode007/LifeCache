package ai.lifecache.app.platform

import ai.lifecache.app.location.FixStore
import ai.lifecache.app.location.LocationRecording
import ai.lifecache.app.location.LocationSource
import ai.lifecache.app.ocr.MlKitOcrEngine
import ai.lifecache.app.sources.AudioSource
import ai.lifecache.app.sources.CalendarSource
import ai.lifecache.app.sources.HealthSource
import ai.lifecache.app.sources.PhotoSource
import ai.lifecache.app.sources.UsageSource
import android.Manifest
import android.app.AppOpsManager
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.provider.Settings
import androidx.activity.ComponentActivity
import androidx.activity.result.ActivityResultLauncher
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.health.connect.client.PermissionController
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * Implements the `ai.lifecache/platform` MethodChannel expected by `lib/ingestion/adapters/native_bridge.dart`.
 *
 * Launchers are registered in [registerLaunchers] during `Activity.onCreate` so the lifecycle state is
 * valid before `STARTED`. All MediaStore / Calendar / UsageStats / Health Connect queries execute off
 * the main thread via a single-threaded executor.
 */
class PlatformChannelHandler(private val activity: ComponentActivity) : MethodChannel.MethodCallHandler {

    private val executor: ExecutorService = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private val prefs by lazy { activity.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE) }

    private val fixStore by lazy { FixStore(activity.applicationContext) }
    private val locationSource by lazy { LocationSource({ fixStore.all() }) }
    private val ocrEngine by lazy { MlKitOcrEngine(activity.applicationContext) }
    private val photoSource by lazy { PhotoSource(activity.contentResolver, ocrEngine) }
    private val calendarSource by lazy { CalendarSource(activity.contentResolver) }
    private val audioSource by lazy { AudioSource(activity.contentResolver) }
    private val usageSource by lazy { UsageSource(activity.applicationContext) }

    private var channel: MethodChannel? = null
    private var pendingResult: MethodChannel.Result? = null
    private var pendingSource: Source? = null

    private lateinit var standardPermissionLauncher: ActivityResultLauncher<Array<String>>
    private lateinit var usageSettingsLauncher: ActivityResultLauncher<Intent>
    private lateinit var healthPermissionLauncher: ActivityResultLauncher<Set<String>>

    fun registerLaunchers() {
        standardPermissionLauncher = activity.registerForActivityResult(
            ActivityResultContracts.RequestMultiplePermissions(),
        ) { _ ->
            val src = pendingSource
            val res = pendingResult
            pendingSource = null
            pendingResult = null
            if (src != null && res != null) {
                val status = standardPermissionStatus(src)
                if (status == "granted" && src == Source.LOCATION) {
                    LocationRecording.start(activity.applicationContext)
                }
                res.success(status)
            }
        }

        usageSettingsLauncher = activity.registerForActivityResult(
            ActivityResultContracts.StartActivityForResult(),
        ) { _ ->
            val res = pendingResult
            pendingSource = null
            pendingResult = null
            res?.success(if (hasUsageStatsPermission()) "granted" else "denied")
        }

        healthPermissionLauncher = activity.registerForActivityResult(
            PermissionController.createRequestPermissionResultContract(),
        ) { granted ->
            val res = pendingResult
            pendingSource = null
            pendingResult = null
            if (res != null) {
                val ok = granted.containsAll(HealthSource.REQUIRED_PERMISSIONS)
                res.success(if (ok) "granted" else "denied")
            }
        }
    }

    fun attach(messenger: BinaryMessenger) {
        channel?.setMethodCallHandler(null)
        channel = MethodChannel(messenger, CHANNEL).apply {
            setMethodCallHandler(this@PlatformChannelHandler)
        }
        // Resume passive location stay-point recording if permission is already held.
        if (standardPermissionStatus(Source.LOCATION) == "granted") {
            LocationRecording.start(activity.applicationContext)
        }
    }

    fun dispose() {
        channel?.setMethodCallHandler(null)
        channel = null
        ocrEngine.close()
        executor.shutdown()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "permissionStatus" -> handlePermissionStatus(call, result)
            "requestPermission" -> handleRequestPermission(call, result)
            "getPhotoMetadata" -> queryAsync(call, result, Source.PHOTO) { since, until ->
                val canLoc = Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
                    hasPermission(Manifest.permission.ACCESS_MEDIA_LOCATION)
                photoSource.query(since, until, canLoc)
            }
            "getStayPoints" -> queryAsync(call, result, Source.LOCATION) { since, until ->
                mainHandler.post { LocationRecording.start(activity.applicationContext) }
                locationSource.stayPoints(since, until)
            }
            "getLocationFixes" -> queryAsync(call, result, Source.LOCATION) { since, until ->
                locationSource.fixes(since, until)
            }
            "getCalendarEvents" -> queryAsync(call, result, Source.CALENDAR) { since, until ->
                calendarSource.query(since, until)
            }
            "getVoiceNotes" -> queryAsync(call, result, Source.AUDIO) { since, until ->
                audioSource.query(since, until)
            }
            "getAppSessions" -> queryAsync(call, result, Source.USAGE) { since, until ->
                usageSource.query(since, until)
            }
            "getHealthIntervals" -> queryAsync(call, result, Source.HEALTH) { since, until ->
                HealthSource.query(activity.applicationContext, since, until)
            }
            else -> result.notImplemented()
        }
    }

    private fun handlePermissionStatus(call: MethodCall, result: MethodChannel.Result) {
        val src = Source.fromWire(call.argument<String>("source"))
        if (src == null) {
            result.success("unsupported")
            return
        }
        if (src == Source.HEALTH) {
            executor.execute {
                val status = when {
                    !HealthSource.isSupported(activity.applicationContext) -> "unsupported"
                    HealthSource.hasPermissions(activity.applicationContext) -> "granted"
                    else -> "denied"
                }
                mainHandler.post { result.success(status) }
            }
            return
        }
        result.success(syncPermissionStatus(src))
    }

    private fun handleRequestPermission(call: MethodCall, result: MethodChannel.Result) {
        val src = Source.fromWire(call.argument<String>("source"))
        if (src == null) {
            result.success("unsupported")
            return
        }
        if (pendingResult != null) {
            result.success("denied")
            return
        }

        if (src == Source.USAGE) {
            if (hasUsageStatsPermission()) {
                result.success("granted")
                return
            }
            pendingResult = result
            pendingSource = src
            val pkgIntent = Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS).apply {
                data = Uri.fromParts("package", activity.packageName, null)
            }
            try {
                usageSettingsLauncher.launch(pkgIntent)
            } catch (_: ActivityNotFoundException) {
                try {
                    usageSettingsLauncher.launch(Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS))
                } catch (_: ActivityNotFoundException) {
                    pendingResult = null
                    pendingSource = null
                    result.success("unsupported")
                }
            }
            return
        }

        if (src == Source.HEALTH) {
            executor.execute {
                val supported = HealthSource.isSupported(activity.applicationContext)
                val alreadyGranted = supported && HealthSource.hasPermissions(activity.applicationContext)
                mainHandler.post {
                    when {
                        !supported -> result.success("unsupported")
                        alreadyGranted -> result.success("granted")
                        else -> {
                            pendingResult = result
                            pendingSource = src
                            try {
                                healthPermissionLauncher.launch(HealthSource.REQUIRED_PERMISSIONS)
                            } catch (_: Throwable) {
                                pendingResult = null
                                pendingSource = null
                                result.success("unsupported")
                            }
                        }
                    }
                }
            }
            return
        }

        val current = standardPermissionStatus(src)
        if (current == "granted") {
            if (src == Source.LOCATION) LocationRecording.start(activity.applicationContext)
            result.success("granted")
            return
        }
        val toRequest = SourcePermissions.toRequest(src, Build.VERSION.SDK_INT)
        if (toRequest.isEmpty()) {
            result.success("granted")
            return
        }
        prefs.edit().putBoolean(requestedKey(src), true).apply()
        pendingResult = result
        pendingSource = src
        standardPermissionLauncher.launch(toRequest.toTypedArray())
    }

    private fun queryAsync(
        call: MethodCall,
        result: MethodChannel.Result,
        source: Source,
        block: (sinceMs: Long, untilMs: Long) -> List<Map<String, Any?>>,
    ) {
        val sinceMs = call.argument<Number>("sinceMs")?.toLong() ?: 0L
        val untilMs = call.argument<Number>("untilMs")?.toLong() ?: System.currentTimeMillis()
        executor.execute {
            val status = if (source == Source.HEALTH) {
                if (HealthSource.hasPermissions(activity.applicationContext)) "granted" else "denied"
            } else {
                syncPermissionStatus(source)
            }
            val rows = if (status == "granted") {
                try {
                    block(sinceMs, untilMs)
                } catch (_: SecurityException) {
                    emptyList()
                } catch (_: Throwable) {
                    emptyList()
                }
            } else {
                emptyList()
            }
            mainHandler.post { result.success(rows) }
        }
    }

    private fun syncPermissionStatus(src: Source): String = when (src) {
        Source.USAGE -> if (hasUsageStatsPermission()) "granted" else "denied"
        Source.HEALTH -> "denied" // handled asynchronously in handlePermissionStatus
        else -> standardPermissionStatus(src)
    }

    private fun standardPermissionStatus(src: Source): String {
        val req = SourcePermissions.required(src, Build.VERSION.SDK_INT)
        val granted = req.map { hasPermission(it) }
        val denied = req.filterIndexed { idx, _ -> !granted[idx] }
        val rationale = denied.map { ActivityCompat.shouldShowRequestPermissionRationale(activity, it) }
        val requestedBefore = prefs.getBoolean(requestedKey(src), false)
        return SourcePermissions.classify(granted, requestedBefore, rationale)
    }

    private fun hasPermission(permission: String): Boolean =
        ContextCompat.checkSelfPermission(activity, permission) == PackageManager.PERMISSION_GRANTED

    private fun hasUsageStatsPermission(): Boolean {
        val appOps = activity.getSystemService(Context.APP_OPS_SERVICE) as? AppOpsManager ?: return false
        val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            appOps.unsafeCheckOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), activity.packageName)
        } else {
            @Suppress("DEPRECATION")
            appOps.checkOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), activity.packageName)
        }
        return mode == AppOpsManager.MODE_ALLOWED
    }

    private fun requestedKey(src: Source): String = "requested_${src.wire}"

    companion object {
        const val CHANNEL = "ai.lifecache/platform"
        private const val PREFS_NAME = "lifecache_permissions"
    }
}
