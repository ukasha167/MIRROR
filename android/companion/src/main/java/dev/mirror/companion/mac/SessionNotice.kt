package dev.mirror.companion.mac

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.graphics.drawable.Icon
import dev.mirror.companion.MainActivity
import dev.mirror.companion.R

/** "In use on MacBook Air", for as long as a window on the Mac shows this phone. */
object SessionNotice {
    private const val CHANNEL = "session"
    private const val ID = 2

    fun show(context: Context, name: String?) {
        val manager = context.getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL, context.getString(R.string.session_channel), NotificationManager.IMPORTANCE_LOW)
                .apply { setShowBadge(false) })
        val open = PendingIntent.getActivity(context, 0, Intent(context, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        val stop = PendingIntent.getBroadcast(context, 0, Intent(context, StopReceiver::class.java), PendingIntent.FLAG_IMMUTABLE)
        manager.notify(ID, Notification.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_laptop)
            .setContentTitle(context.getString(R.string.session_title, name ?: context.getString(R.string.the_mac)))
            .setContentIntent(open)
            .addAction(Notification.Action.Builder(Icon.createWithResource(context, R.drawable.ic_laptop), context.getString(R.string.disconnect), stop).build())
            .setCategory(Notification.CATEGORY_STATUS)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .build())
    }

    fun end(context: Context) = context.getSystemService(NotificationManager::class.java).cancel(ID)

    /** "Disconnect" in the notification. Not exported. */
    class StopReceiver : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) = MacLink.disconnect()
    }
}
