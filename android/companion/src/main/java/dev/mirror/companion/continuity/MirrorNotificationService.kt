package dev.mirror.companion.continuity

import android.annotation.SuppressLint
import android.app.ActivityOptions
import android.app.Notification
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.RemoteInput
import android.content.ComponentName
import android.content.Intent
import android.content.res.Resources
import android.graphics.Bitmap
import android.graphics.Canvas
import android.os.Build
import android.os.Bundle
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import android.util.Log
import android.util.LruCache
import dev.mirror.link.LinkMessages.CallAction
import dev.mirror.link.LinkMessages.MediaAction
import dev.mirror.link.LinkMessages.NotificationKind
import java.io.ByteArrayOutputStream

/**
 * Mirrors notifications, inline replies, action buttons, two-way dismiss, click-to-open,
 * incoming calls, Live Updates and Now Playing to Mirror's helper over [ContinuityLink].
 *
 * Carries over `sendInlineReply` and `findReplyAction` from archive/first-design.
 */
class MirrorNotificationService : NotificationListenerService(), ContinuityLink.Listener {
    private val iconCache = LruCache<String, ByteArray>(48)
    private var mediaWatcher: MediaWatcher? = null

    override fun onListenerConnected() {
        super.onListenerConnected()
        ContinuityLink.attach(this)
        val watcher = MediaWatcher(
            context = this,
            listenerComponent = ComponentName(this, MirrorNotificationService::class.java),
            appLabel = ::appLabel,
            onUpdate = ContinuityLink::sendNowPlaying,
        )
        // What plays comes last: it ends the list for the Mac.
        syncAll()
        mediaWatcher = watcher
        watcher.start()
    }

    override fun onListenerDisconnected() {
        mediaWatcher?.stop()
        mediaWatcher = null
        ContinuityLink.detach(this)
        super.onListenerDisconnected()
    }

    override fun onDestroy() {
        mediaWatcher?.stop()
        mediaWatcher = null
        ContinuityLink.detach(this)
        super.onDestroy()
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?, rankingMap: RankingMap?) {
        sbn ?: return
        parse(sbn, rankingMap)?.let { ContinuityLink.sendNotification(it) }
    }

    override fun onNotificationRemoved(sbn: StatusBarNotification?) {
        sbn ?: return
        ContinuityLink.sendRemoved(sbn.key)
    }

    // MARK: - ContinuityLink.Listener

    override fun syncAll() {
        val current = try { activeNotifications } catch (_: SecurityException) { null } ?: emptyArray()
        val ranks = try { currentRanking } catch (_: SecurityException) { null }
        for (sbn in current) {
            parse(sbn, ranks)?.let { ContinuityLink.sendNotification(it) }
        }
        mediaWatcher?.publish()
    }

    override fun reply(key: String, text: String) {
        sendInlineReply(key, text)
    }

    override fun invokeAction(key: String, index: Int) {
        val sbn = findByKey(key) ?: return
        val action = nonReplyActions(sbn.notification).getOrNull(index) ?: return
        try {
            action.actionIntent?.send()
        } catch (e: Exception) {
            Log.w(TAG, "Failed invoking notification action $index for $key", e)
        }
    }

    override fun dismiss(key: String) {
        try {
            cancelNotification(key)
        } catch (e: Exception) {
            Log.w(TAG, "Failed dismissing notification $key", e)
        }
    }

    override fun open(key: String, display: Int) {
        val sbn = findByKey(key) ?: return
        val options = if (display > 0) ActivityOptions.makeBasic().setLaunchDisplayId(display).toBundle() else null
        val content = sbn.notification.contentIntent
        // Android does this for a tap in its own shade only.
        if ((sbn.notification.flags and Notification.FLAG_AUTO_CANCEL) != 0) dismiss(key)
        if (content != null) {
            try {
                if (Build.VERSION.SDK_INT >= 34) {
                    val opt = ActivityOptions.makeBasic()
                        .apply { if (display > 0) setLaunchDisplayId(display) }
                        .setPendingIntentBackgroundActivityStartMode(ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOWED)
                    content.send(this, 0, null, null, null, null, opt.toBundle())
                } else {
                    content.send(this, 0, null, null, null, null, options)
                }
                return
            } catch (e: Exception) {
                Log.w(TAG, "contentIntent failed for $key, falling back to package launch", e)
            }
        }
        val launch = packageManager.getLaunchIntentForPackage(sbn.packageName) ?: return
        launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        try {
            startActivity(launch, options)
        } catch (e: Exception) {
            Log.w(TAG, "Fallback launch failed for ${sbn.packageName}", e)
        }
    }

    override fun mediaCommand(action: MediaAction) {
        mediaWatcher?.execute(action)
    }

    override fun callCommand(key: String, action: CallAction) {
        val sbn = findByKey(key)
        if (sbn == null) {
            Log.w(TAG, "No call $key for $action")
        } else {
            if (action == CallAction.DECLINE) {
                val decline = declineIntent(sbn.notification)
                if (decline != null) {
                    try {
                        decline.send()
                        return
                    } catch (e: Exception) {
                        Log.w(TAG, "The call's own decline failed for $key", e)
                    }
                }
            }
            val allActions = sbn.notification.actions.orEmpty().toList()
            val titles = allActions.map { it.title?.toString().orEmpty() }
            val matchIndex = NotificationParser.findCallActionIndex(titles, action)
            if (matchIndex in allActions.indices) {
                try {
                    allActions[matchIndex].actionIntent?.send()
                    return
                } catch (e: Exception) {
                    Log.w(TAG, "Call action $action failed for $key", e)
                }
            }
        }
        // The helper stops the ringer. Muting the ring volume here would last past this call.
    }

    /** CallStyle names it, whatever language the button is in. */
    private fun declineIntent(notification: Notification): PendingIntent? =
        if (Build.VERSION.SDK_INT >= 33) notification.extras?.getParcelable(Notification.EXTRA_DECLINE_INTENT, PendingIntent::class.java)
        else @Suppress("DEPRECATION") notification.extras?.getParcelable(Notification.EXTRA_DECLINE_INTENT)

    // MARK: - Inline reply (carried over from archive/first-design)

    fun sendInlineReply(notificationKey: String, replyText: String): Boolean {
        val sbn = findByKey(notificationKey) ?: return false
        val action = findReplyAction(sbn.notification) ?: return false
        val remoteInputs = action.remoteInputs ?: return false
        val replyIntent = Intent()
        val bundle = Bundle()
        for (input in remoteInputs) {
            bundle.putCharSequence(input.resultKey, replyText)
        }
        RemoteInput.addResultsToIntent(remoteInputs, replyIntent, bundle)
        return try {
            action.actionIntent.send(this, 0, replyIntent)
            true
        } catch (e: Exception) {
            Log.w(TAG, "Failed sending inline reply for $notificationKey", e)
            false
        }
    }

    private fun findReplyAction(notification: Notification): Notification.Action? {
        val actions = notification.actions ?: return null
        for (action in actions) {
            val remoteInputs = action.remoteInputs ?: continue
            for (input in remoteInputs) {
                if (input.allowFreeFormInput) return action
            }
        }
        return null
    }

    private fun nonReplyActions(notification: Notification): List<Notification.Action> {
        val reply = findReplyAction(notification)
        return notification.actions.orEmpty().filter { it !== reply && it.actionIntent != null }
    }

    private fun findByKey(key: String): StatusBarNotification? =
        try { activeNotifications?.find { it.key == key } } catch (_: SecurityException) { null }

    // MARK: - Parsing

    private fun parse(sbn: StatusBarNotification, ranks: RankingMap?): ParsedNotice? {
        val n = sbn.notification
        val extras = n.extras ?: Bundle.EMPTY
        val title = NotificationParser.cap(extras.getCharSequence(Notification.EXTRA_TITLE)?.toString(), 200)
        val body = NotificationParser.cap(
            extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString()
                ?: extras.getCharSequence(Notification.EXTRA_TEXT)?.toString(),
            1000
        )
        val template = extras.getString(Notification.EXTRA_TEMPLATE)
        val isPromoted = isPromotedLiveUpdate(n)
        val progress = NotificationParser.normalizeProgress(
            extras.getInt(Notification.EXTRA_PROGRESS, -1),
            extras.getInt(Notification.EXTRA_PROGRESS_MAX, 0),
            extras.getBoolean(Notification.EXTRA_PROGRESS_INDETERMINATE, false)
        )
        val hasChronometer = extras.getBoolean(Notification.EXTRA_SHOW_CHRONOMETER, false)
        val countsDown = extras.getBoolean(Notification.EXTRA_CHRONOMETER_COUNT_DOWN, false)
        val isOngoing = (n.flags and Notification.FLAG_ONGOING_EVENT) != 0
        val shortCritical = shortCriticalText(n)
        val kind = NotificationParser.classify(
            category = n.category,
            template = template,
            isOngoing = isOngoing,
            isPromotedOngoing = isPromoted,
            hasChronometer = hasChronometer,
            progress = progress,
            shortCriticalText = shortCritical,
            callType = extras.getInt(Notification.EXTRA_CALL_TYPE, NotificationParser.CALL_UNKNOWN),
            hasFullScreen = n.fullScreenIntent != null,
        )
        val isGroupSummary = (n.flags and Notification.FLAG_GROUP_SUMMARY) != 0
        val isForeground = (n.flags and Notification.FLAG_FOREGROUND_SERVICE) != 0
        if (NotificationParser.shouldSkip(sbn.packageName, isGroupSummary, isForeground, kind, title, body, isOngoing)) {
            return null
        }
        val replyAction = findReplyAction(n)
        val actionLabels = nonReplyActions(n).map { it.title?.toString().orEmpty() }
        val chronometerEnd = if (hasChronometer && countsDown && n.`when` > 0L) n.`when` else 0L
        val liveStatus = if (kind == NotificationKind.LIVE_UPDATE) {
            NotificationParser.extractLiveStatus(
                shortCritical,
                extras.getCharSequence(Notification.EXTRA_SUB_TEXT)?.toString(),
                title,
                body,
                progress
            )
        } else ""
        return ParsedNotice(
            key = NotificationParser.cap(sbn.key, 256),
            app = NotificationParser.cap(sbn.packageName, 160),
            appLabel = NotificationParser.cap(appLabel(sbn.packageName), 80),
            title = title,
            text = body,
            timestampMs = sbn.postTime,
            kind = kind,
            clearable = sbn.isClearable,
            replyLabel = NotificationParser.cap(replyAction?.title?.toString(), 40),
            actions = NotificationParser.formatActions(actionLabels),
            liveStatus = liveStatus,
            progress = progress,
            chronometerEndMs = chronometerEnd,
            accentColor = n.color,
            icon = appIconPng(sbn.packageName),
            redacted = NotificationParser.isRedacted(title, body, redactedPhrase),
            quiet = isQuiet(sbn.key, ranks),
        )
    }

    /** Silent by its channel, or by Do Not Disturb. */
    private fun isQuiet(key: String, ranks: RankingMap?): Boolean {
        val rank = Ranking()
        if (ranks?.getRanking(key, rank) != true) return false
        return rank.importance < NotificationManager.IMPORTANCE_DEFAULT || !rank.matchesInterruptionFilter()
    }

    /** What Android writes in place of a one-time code. Not part of the SDK, so it may be missing. */
    @get:SuppressLint("DiscouragedApi")
    private val redactedPhrase: String? get() = try {
        val system = Resources.getSystem()
        val id = system.getIdentifier("redacted_notification_message", "string", "android")
        if (id == 0) null else system.getString(id)
    } catch (_: Resources.NotFoundException) {
        null
    }

    private fun isPromotedLiveUpdate(notification: Notification): Boolean = try {
        val field = Notification::class.java.getField("FLAG_PROMOTED_ONGOING")
        (notification.flags and field.getInt(null)) != 0
    } catch (_: Exception) {
        false
    }

    private fun shortCriticalText(notification: Notification): String? = try {
        val method = Notification::class.java.getMethod("getShortCriticalText")
        method.invoke(notification) as? String
    } catch (_: Exception) {
        null
    }

    private fun appLabel(pkg: String): String = try {
        packageManager.getApplicationLabel(packageManager.getApplicationInfo(pkg, 0)).toString()
    } catch (_: Exception) {
        pkg
    }

    private fun appIconPng(pkg: String): ByteArray {
        iconCache.get(pkg)?.let { return it }
        return try {
            val drawable = packageManager.getApplicationIcon(pkg)
            val bitmap = Bitmap.createBitmap(64, 64, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bitmap)
            drawable.setBounds(0, 0, 64, 64)
            drawable.draw(canvas)
            val out = ByteArrayOutputStream()
            bitmap.compress(Bitmap.CompressFormat.PNG, 90, out)
            bitmap.recycle()
            val bytes = out.toByteArray()
            val result = if (bytes.size <= NotificationParser.MAX_ICON_BYTES) bytes else ByteArray(0)
            iconCache.put(pkg, result)
            result
        } catch (_: Exception) {
            ByteArray(0)
        }
    }

    companion object {
        private const val TAG = "MirrorNotifService"
    }
}
