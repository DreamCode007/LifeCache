package ai.lifecache.app.sources

import android.content.Context
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.SleepSessionRecord
import androidx.health.connect.client.records.StepsRecord
import androidx.health.connect.client.request.ReadRecordsRequest
import androidx.health.connect.client.time.TimeRangeFilter
import kotlinx.coroutines.runBlocking
import java.time.Instant

/**
 * Reads steps and sleep session intervals from Android Health Connect.
 * Values are kept on-device and mapped to the `getHealthIntervals` channel contract:
 * `[{id, kind: 'steps' | 'sleep', startMs, endMs, value}]`.
 */
object HealthSource {

    const val MAX_ROWS = 1000

    val REQUIRED_PERMISSIONS: Set<String> = setOf(
        HealthPermission.getReadPermission(StepsRecord::class),
        HealthPermission.getReadPermission(SleepSessionRecord::class),
    )

    fun isSupported(context: Context): Boolean {
        return try {
            HealthConnectClient.getSdkStatus(context) == HealthConnectClient.SDK_AVAILABLE
        } catch (_: Throwable) {
            false
        }
    }

    fun hasPermissions(context: Context): Boolean {
        if (!isSupported(context)) return false
        return try {
            val client = HealthConnectClient.getOrCreate(context)
            runBlocking {
                client.permissionController.getGrantedPermissions().containsAll(REQUIRED_PERMISSIONS)
            }
        } catch (_: Throwable) {
            false
        }
    }

    fun query(context: Context, sinceMs: Long, untilMs: Long): List<Map<String, Any?>> {
        if (!isSupported(context) || untilMs <= sinceMs) return emptyList()
        return try {
            val client = HealthConnectClient.getOrCreate(context)
            val range = TimeRangeFilter.between(Instant.ofEpochMilli(sinceMs), Instant.ofEpochMilli(untilMs))
            runBlocking {
                val granted = client.permissionController.getGrantedPermissions()
                val out = ArrayList<Map<String, Any?>>()

                if (HealthPermission.getReadPermission(StepsRecord::class) in granted) {
                    var token: String? = null
                    do {
                        val resp = client.readRecords(
                            ReadRecordsRequest(
                                recordType = StepsRecord::class,
                                timeRangeFilter = range,
                                pageToken = token,
                            ),
                        )
                        for (r in resp.records) {
                            if (out.size >= MAX_ROWS) break
                            val startMs = r.startTime.toEpochMilli()
                            val endMs = r.endTime.toEpochMilli()
                            out += mapOf(
                                "id" to r.metadata.id.ifBlank { "steps_$startMs" },
                                "kind" to "steps",
                                "startMs" to startMs,
                                "endMs" to endMs,
                                "value" to r.count.toDouble(),
                            )
                        }
                        token = resp.pageToken
                    } while (token != null && out.size < MAX_ROWS)
                }

                if (HealthPermission.getReadPermission(SleepSessionRecord::class) in granted && out.size < MAX_ROWS) {
                    var token: String? = null
                    do {
                        val resp = client.readRecords(
                            ReadRecordsRequest(
                                recordType = SleepSessionRecord::class,
                                timeRangeFilter = range,
                                pageToken = token,
                            ),
                        )
                        for (r in resp.records) {
                            if (out.size >= MAX_ROWS) break
                            val startMs = r.startTime.toEpochMilli()
                            val endMs = r.endTime.toEpochMilli()
                            val minutes = ((endMs - startMs).coerceAtLeast(0L)) / 60_000.0
                            out += mapOf(
                                "id" to r.metadata.id.ifBlank { "sleep_$startMs" },
                                "kind" to "sleep",
                                "startMs" to startMs,
                                "endMs" to endMs,
                                "value" to minutes,
                            )
                        }
                        token = resp.pageToken
                    } while (token != null && out.size < MAX_ROWS)
                }

                out
            }
        } catch (_: Throwable) {
            emptyList()
        }
    }
}
