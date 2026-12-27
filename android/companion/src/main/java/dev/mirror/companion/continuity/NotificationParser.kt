package dev.mirror.companion.continuity

import dev.mirror.link.LinkMessages.CallAction
import dev.mirror.link.LinkMessages.NotificationKind

/** Pure-Kotlin representation of a notification ready for Binder / link 1.18. */
data class ParsedNotice(
    val key: String,
    val app: String,
    val appLabel: String,
    val title: String,
    val text: String,
    val timestampMs: Long,
    val kind: NotificationKind,
    val clearable: Boolean,
    val replyLabel: String,
    val actions: String,
    val liveStatus: String,
    val progress: Int,
    val chronometerEndMs: Long,
    val accentColor: Int,
    val icon: ByteArray,
    val redacted: Boolean,
    /** The phone itself made no sound for it. */
    val quiet: Boolean,
)

/** Pure-Kotlin representation of active phone media playback. */
data class ParsedMedia(
    val active: Boolean,
    val playing: Boolean,
    val app: String,
    val appLabel: String,
    val title: String,
    val artist: String,
    val album: String,
    val durationMs: Long,
    val positionMs: Long,
    val artwork: ByteArray,
) {
    companion object {
        val INACTIVE = ParsedMedia(false, false, "", "", "", "", "", 0L, 0L, ByteArray(0))
    }
}

/**
 * Classifies Android notifications into alerts, incoming calls and Live Updates, detects
 * Android 15+ OTP redaction placeholders, and matches call action buttons without needing
 * Android framework classes at test time.
 */
object NotificationParser {
    const val NO_PROGRESS = 255
    const val MAX_ACTIONS = 3
    const val MAX_ICON_BYTES = 32 * 1024
    const val MAX_ARTWORK_BYTES = 64 * 1024

    private val REDACTED_PHRASES = listOf(
        "sensitive notification content hidden",
        "sensitive content hidden",
        "contents hidden",
        "content hidden",
    )

    private val LIVE_CATEGORIES = setOf("navigation", "transport", "progress", "stopwatch", "workout")
    private val DECLINE_WORDS = listOf("decline", "reject", "hang up", "end call", "dismiss")
    private val SILENCE_WORDS = listOf("silence", "mute")

    // Notification.CallStyle.CALL_TYPE_*
    const val CALL_UNKNOWN = 0
    const val CALL_INCOMING = 1
    const val CALL_ONGOING = 2
    const val CALL_SCREENING = 3

    fun classify(
        category: String?,
        template: String?,
        isOngoing: Boolean,
        isPromotedOngoing: Boolean,
        hasChronometer: Boolean,
        progress: Int,
        shortCriticalText: String?,
        callType: Int = CALL_UNKNOWN,
        hasFullScreen: Boolean = false,
    ): NotificationKind {
        if (category == "call" || template?.contains("CallStyle") == true) {
            // An answered or outgoing call has nothing to decline or to silence.
            val rings = when (callType) {
                CALL_INCOMING, CALL_SCREENING -> true
                CALL_ONGOING -> false
                else -> hasFullScreen
            }
            return if (rings) NotificationKind.CALL else NotificationKind.ONGOING_CALL
        }
        if (isPromotedOngoing || !shortCriticalText.isNullOrBlank()) {
            return NotificationKind.LIVE_UPDATE
        }
        val hasProgress = progress in 0..100
        if (isOngoing && (hasProgress || hasChronometer || category in LIVE_CATEGORIES)) {
            return NotificationKind.LIVE_UPDATE
        }
        return NotificationKind.ALERT
    }

    /** The buttons of a player. Its session tells the Mac what plays, and these texts are often late. */
    fun isPlayer(template: String?): Boolean = template?.contains("Media") == true

    /** [systemPhrase] is Android's own text for it in the phone's language. */
    fun isRedacted(title: String?, text: String?, systemPhrase: String? = null): Boolean {
        val combined = listOfNotNull(title, text).joinToString(" ").trim().lowercase()
        if (combined.isEmpty()) return false
        if (!systemPhrase.isNullOrBlank() && combined.contains(systemPhrase.trim().lowercase())) return true
        return REDACTED_PHRASES.any { combined.contains(it) }
    }

    /** Mail apps may put the subject in the short text only, and a code may stand in either. */
    fun body(text: String?, bigText: String?): String {
        val short = text?.trim().orEmpty()
        val long = bigText?.trim().orEmpty()
        return cap(if (long.contains(short)) long else if (short.contains(long)) short else "$short\n$long", 1000)
    }

    fun normalizeProgress(progress: Int, max: Int, indeterminate: Boolean): Int {
        if (indeterminate || max <= 0 || progress < 0) return NO_PROGRESS
        return ((progress.toLong() * 100L) / max.toLong()).toInt().coerceIn(0, 100)
    }

    fun extractLiveStatus(
        shortCriticalText: String?,
        subText: String?,
        title: String,
        text: String,
        progress: Int,
    ): String {
        val direct = shortCriticalText?.trim().orEmpty()
        if (direct.isNotEmpty()) return cap(direct, 32)
        val sub = subText?.trim().orEmpty()
        if (sub.isNotEmpty() && sub.length <= 24) return cap(sub, 32)
        if (progress in 0..100) return "$progress%"
        val body = text.trim()
        if (body.isNotEmpty()) return cap(body, 32)
        return cap(title.trim(), 32)
    }

    fun formatActions(labels: List<String>): String =
        labels.map { cap(it.replace('\n', ' ').trim(), 40) }
            .filter { it.isNotEmpty() }
            .take(MAX_ACTIONS)
            .joinToString("\n")

    fun findCallActionIndex(actionTitles: List<String>, action: CallAction): Int {
        val words = if (action == CallAction.DECLINE) DECLINE_WORDS else SILENCE_WORDS
        for ((index, raw) in actionTitles.withIndex()) {
            val lower = raw.trim().lowercase()
            // Whole words: "Send message" is no "end".
            if (words.any { Regex("\\b${Regex.escape(it)}\\b").containsMatchIn(lower) }) return index
        }
        return -1
    }

    fun shouldSkip(
        packageName: String,
        isGroupSummary: Boolean,
        isForegroundService: Boolean,
        kind: NotificationKind,
        title: String,
        text: String,
        isOngoing: Boolean = false,
    ): Boolean {
        if (packageName == "dev.mirror.companion") return true
        if (isGroupSummary && kind == NotificationKind.ALERT) return true
        // "USB debugging connected" and the like: a state of the phone, no news.
        if (isOngoing && kind == NotificationKind.ALERT) return true
        if (isForegroundService && kind == NotificationKind.ALERT) return true
        if (title.isBlank() && text.isBlank() && kind == NotificationKind.ALERT) return true
        return false
    }

    fun cap(value: String?, limit: Int): String {
        val clean = value?.trim().orEmpty()
        return if (clean.length <= limit) clean else clean.substring(0, limit)
    }
}
