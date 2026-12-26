package dev.mirror.companion.share

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.os.Build
import android.text.format.Formatter
import dev.mirror.companion.R

/** One notice for all files that move now. On Android 16 and later it is a Live Update, which the status bar shows too. */
object ProgressNotice {
    private const val CHANNEL = "files"
    private const val ID = 1
    private const val WHOLE = 1000

    fun show(context: Context, title: String, toPhone: Boolean, done: Long, total: Long) {
        if (total <= 0) return end(context)
        val manager = context.getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL, context.getString(R.string.files_channel), NotificationManager.IMPORTANCE_LOW))
        val part = permille(done, total)
        val notice = Notification.Builder(context, CHANNEL)
            .setSmallIcon(if (toPhone) android.R.drawable.stat_sys_download else android.R.drawable.stat_sys_upload)
            .setContentTitle(title)
            .setContentText(context.getString(if (toPhone) R.string.files_to_phone else R.string.files_to_mac,
                Formatter.formatShortFileSize(context, done), Formatter.formatShortFileSize(context, total)))
            .setOngoing(true)
            .setOnlyAlertOnce(true)
        if (Build.VERSION.SDK_INT >= 36) {
            notice.setStyle(Notification.ProgressStyle().addProgressSegment(Notification.ProgressStyle.Segment(WHOLE)).setProgress(part))
                .setShortCriticalText("${part / 10}%")
                .extras.putBoolean("android.requestPromotedOngoing", true)
        } else {
            notice.setProgress(WHOLE, part, false)
        }
        manager.notify(ID, notice.build())
    }

    fun end(context: Context) = context.getSystemService(NotificationManager::class.java).cancel(ID)

    fun permille(done: Long, total: Long): Int = (done.coerceIn(0, total).toDouble() / total * WHOLE).toInt()
}
