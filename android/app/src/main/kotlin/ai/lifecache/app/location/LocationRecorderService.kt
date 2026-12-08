package ai.lifecache.app.location

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Bundle
import android.os.IBinder
import android.os.Looper

/**
 * Foreground service that notes where the person stays. Fixes go to [FixStore] only; nothing leaves the
 * device. It uses the framework [LocationManager] (a low-power provider plus the passive provider, which
 * piggybacks on other apps' requests), so there is no Google Play Services dependency.
 */
class LocationRecorderService : Service(), LocationListener {

    private var manager: LocationManager? = null
    private lateinit var store: FixStore
    private var lastStoredMs = 0L

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        store = FixStore(applicationContext)
        manager = getSystemService(Context.LOCATION_SERVICE) as? LocationManager
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            unsubscribe()
            stopSelf()
            return START_NOT_STICKY
        }
        try {
            startInForeground()
        } catch (e: IllegalStateException) {
            // Android 12+ refuses to start a foreground service from the background.
            stopSelf()
            return START_NOT_STICKY
        } catch (e: SecurityException) {
            stopSelf()
            return START_NOT_STICKY
        }
        unsubscribe()
        if (!subscribe()) {
            stopSelf()
            return START_NOT_STICKY
        }
        store.purgeOlderThan(System.currentTimeMillis() - FixStore.RETENTION_MS)
        return START_STICKY
    }

    override fun onDestroy() {
        unsubscribe()
        super.onDestroy()
    }

    private fun startInForeground() {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(CHANNEL_ID, "Place recording", NotificationManager.IMPORTANCE_LOW).apply {
                description = "Shown while LifeCache notes where you stay. Location never leaves this device."
                setShowBadge(false)
            }
            nm.createNotificationChannel(channel)
        }
        val launch = packageManager.getLaunchIntentForPackage(packageName)
        val pending = if (launch != null) {
            PendingIntent.getActivity(this, 0, launch, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        } else {
            null
        }
        @Suppress("DEPRECATION")
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) Notification.Builder(this, CHANNEL_ID) else Notification.Builder(this)
        val notification = builder
            .setContentTitle("LifeCache is noting where you stay")
            .setContentText("Location stays on this device.")
            .setSmallIcon(android.R.drawable.ic_menu_mylocation)
            .setOngoing(true)
            .setContentIntent(pending)
            .build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION)
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    /** Returns false when no provider could be used (for example the permission was revoked). */
    private fun subscribe(): Boolean {
        val m = manager ?: return false
        var any = false
        try {
            val providers = ArrayList<String>()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && m.getProviders(true).contains(LocationManager.FUSED_PROVIDER)) {
                providers += LocationManager.FUSED_PROVIDER
            } else if (m.isProviderEnabled(LocationManager.NETWORK_PROVIDER)) {
                providers += LocationManager.NETWORK_PROVIDER
            }
            providers += LocationManager.PASSIVE_PROVIDER
            for (p in providers) {
                m.requestLocationUpdates(p, MIN_TIME_MS, MIN_DISTANCE_M, this, Looper.getMainLooper())
                any = true
            }
        } catch (e: SecurityException) {
            return false
        } catch (e: IllegalArgumentException) {
            return false
        }
        return any
    }

    private fun unsubscribe() {
        try {
            manager?.removeUpdates(this)
        } catch (e: SecurityException) {
            // Nothing to remove if the permission is gone.
        }
    }

    override fun onLocationChanged(location: Location) {
        val t = location.time
        val accuracy = if (location.hasAccuracy()) location.accuracy.toDouble() else DEFAULT_ACCURACY_M
        if (accuracy > MAX_ACCURACY_M) return
        if (t - lastStoredMs < MIN_STORE_INTERVAL_MS) return
        lastStoredMs = t
        store.insert(Fix(t, location.latitude, location.longitude, accuracy))
    }

    // These three are abstract on API 24-29 and default methods later; implementing them keeps old devices safe.
    @Deprecated("Deprecated in Java")
    override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) = Unit

    override fun onProviderEnabled(provider: String) = Unit

    override fun onProviderDisabled(provider: String) = Unit

    companion object {
        const val ACTION_STOP = "ai.lifecache.app.location.STOP"
        private const val CHANNEL_ID = "lifecache_location"
        private const val NOTIFICATION_ID = 7301
        private const val MIN_TIME_MS = 60_000L
        private const val MIN_DISTANCE_M = 25f
        private const val MIN_STORE_INTERVAL_MS = 30_000L
        private const val MAX_ACCURACY_M = 200.0
        private const val DEFAULT_ACCURACY_M = 100.0
    }
}

/** Start and stop the recorder from the rest of the app. */
object LocationRecording {
    /** Must be called while the app is visible (a user action or app start). Returns false if refused. */
    fun start(context: Context): Boolean {
        val intent = Intent(context, LocationRecorderService::class.java)
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) context.startForegroundService(intent) else context.startService(intent)
            true
        } catch (e: IllegalStateException) {
            false
        } catch (e: SecurityException) {
            false
        }
    }

    fun stop(context: Context) {
        val intent = Intent(context, LocationRecorderService::class.java).setAction(LocationRecorderService.ACTION_STOP)
        try {
            context.startService(intent)
        } catch (e: IllegalStateException) {
            context.stopService(Intent(context, LocationRecorderService::class.java))
        }
    }
}
