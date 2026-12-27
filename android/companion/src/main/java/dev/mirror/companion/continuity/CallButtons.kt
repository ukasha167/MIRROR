package dev.mirror.companion.continuity

import android.app.ActivityOptions
import android.app.Notification
import android.app.PendingIntent
import android.content.Context
import android.os.Build
import android.service.notification.StatusBarNotification
import android.util.Log
import dev.mirror.link.LinkMessages.CallAction

/** Presses the buttons of a call's notification. CallStyle names each intent, whatever language the button is in. */
internal class CallButtons(private val context: Context, private val active: () -> Array<out StatusBarNotification>) {
    fun command(key: String, action: CallAction) {
        val notification = find(key)?.notification ?: return
        if (action == CallAction.DECLINE && press(notification, Notification.EXTRA_DECLINE_INTENT)) return
        val buttons = notification.actions.orEmpty().toList()
        val index = NotificationParser.findCallActionIndex(buttons.map { it.title?.toString().orEmpty() }, action)
        // The helper stops the ringer. Muting the ring volume here would last past this call.
        buttons.getOrNull(index)?.actionIntent?.let(::send)
    }

    /** Without such a button the helper asks Telecom, which knows the calls of the phone's own dialer. */
    fun answer(key: String) {
        find(key)?.let { press(it.notification, Notification.EXTRA_ANSWER_INTENT) }
    }

    /** An app may take a new notification when the call is answered. */
    fun hangUp(key: String) {
        find(key)?.let { if (press(it.notification, Notification.EXTRA_HANG_UP_INTENT)) return }
        // user|package|id|tag|uid
        val app = key.split("|").getOrNull(1) ?: return
        active().any { it.packageName == app && press(it.notification, Notification.EXTRA_HANG_UP_INTENT) }
    }

    private fun find(key: String) = active().find { it.key == key }

    private fun press(notification: Notification, name: String): Boolean = intent(notification, name)?.let(::send) ?: false

    private fun intent(notification: Notification, name: String): PendingIntent? =
        if (Build.VERSION.SDK_INT >= 33) notification.extras?.getParcelable(name, PendingIntent::class.java)
        else @Suppress("DEPRECATION") notification.extras?.getParcelable(name)

    private fun send(intent: PendingIntent): Boolean = try {
        // Answer may open the app's call screen.
        val options = ActivityOptions.makeBasic()
        if (Build.VERSION.SDK_INT >= 34) {
            options.setPendingIntentBackgroundActivityStartMode(ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOWED)
        }
        intent.send(context, 0, null, null, null, null, options.toBundle())
        true
    } catch (e: PendingIntent.CanceledException) {
        Log.w("MirrorCalls", "The call's button is gone", e)
        false
    }
}
