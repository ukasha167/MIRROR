package dev.mirror.companion.continuity

import android.app.Notification
import android.app.Notification.Metric.TimeDifference
import android.content.Context
import android.os.Build
import android.os.SystemClock
import android.util.Log
import androidx.annotation.RequiresApi
import java.time.Duration

/** What a clock of a notification shows. Times are in milliseconds, and [zeroAt] is a time of day. */
data class ClockReading(val label: String, val isTimer: Boolean, val zeroAt: Long?, val pausedMs: Long?)

/**
 * Android 17's MetricStyle, which the Clock uses for its timers and its stopwatch. Such a notification may leave its title,
 * its text and its chronometer empty.
 */
object NoticeMetrics {
    private const val TAG = "MirrorNotifService"

    fun clock(context: Context, notification: Notification): ClockReading? {
        // Most notifications end here, without a second look.
        if (Build.VERSION.SDK_INT < 37 || notification.extras?.getString(Notification.EXTRA_TEMPLATE)?.contains("MetricStyle") != true) return null
        return try {
            read(context, notification)
        } catch (e: Exception) { // Another app wrote it.
            Log.w(TAG, "The metrics of a notification cannot be read", e)
            null
        }
    }

    @RequiresApi(37)
    private fun read(context: Context, notification: Notification): ClockReading? {
        val style = Notification.Builder.recoverBuilder(context, notification).style as? Notification.MetricStyle ?: return null
        val metric = (listOfNotNull(style.criticalMetric) + style.metrics).firstOrNull { it.value is TimeDifference } ?: return null
        val value = metric.value as TimeDifference
        val zero = value.zeroTime?.toEpochMilli()
            ?: value.zeroElapsedRealtime?.let { System.currentTimeMillis() - SystemClock.elapsedRealtime() + it }
        return ClockReading(metric.label?.toString().orEmpty(), value.isTimer, zero, value.pausedDuration?.toMillis())
    }

    /** The end of a timer that runs, for the Mac to count down to. 0 for all others. */
    fun end(clock: ClockReading?): Long = clock?.takeIf { it.isTimer && it.pausedMs == null }?.zeroAt?.coerceAtLeast(0) ?: 0

    /** The time that a paused clock shows, as "4:05". Empty for one that runs: the Mac would show an old time. */
    fun paused(clock: ClockReading?): String {
        val seconds = Duration.ofMillis(clock?.pausedMs ?: return "").abs().seconds
        val (hours, minutes, rest) = Triple(seconds / 3600, seconds % 3600 / 60, seconds % 60)
        fun two(number: Long) = number.toString().padStart(2, '0')
        return if (hours > 0) "$hours:${two(minutes)}:${two(rest)}" else "$minutes:${two(rest)}"
    }
}
