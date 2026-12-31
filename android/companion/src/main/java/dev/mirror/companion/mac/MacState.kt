package dev.mirror.companion.mac

/** How far away the Mac is. The numbers are those of MacChannel. */
enum class Reach { AWAY, NEARBY, CONNECTED }

/** What is known about the one Mac that this phone is paired with. */
data class MacState(
    /** Null until the Mac has told it. */
    val name: String? = null,
    val reach: Reach = Reach.AWAY,
    /** Windows on the Mac that show this phone now. */
    val sessions: Int = 0,
    /** In milliseconds since 1970, or 0. */
    val lastSeen: Long = 0,
)

/** All files that move now, as one. */
data class Moving(val title: String, val toPhone: Boolean, val done: Long, val total: Long) {
    val part: Float get() = if (total <= 0) 0f else (done.toDouble() / total).toFloat().coerceIn(0f, 1f)
}

/** A file that arrived on the other side. */
data class MovedFile(
    val id: String,
    val name: String,
    val mime: String,
    /** -1 for a folder, and when nobody knows it. */
    val size: Long,
    val toPhone: Boolean,
    /** It lies in the phone's Download folder. */
    val inDownload: Boolean,
    val at: Long,
    /** Where this app read it, when the user chose it here. */
    val address: String = "",
)

/** One time that the phone was used from the Mac. */
data class MacSession(
    val start: Long,
    /** 0 while it runs. */
    val end: Long = 0,
)

/** Lists with the newest first, and what each event does to them. */
object MacHistory {
    const val MOST = 200

    fun add(files: List<MovedFile>, file: MovedFile): List<MovedFile> = (listOf(file) + files.filter { it.id != file.id }).take(MOST)

    /** The helper tells how many windows are open. Two windows are one session. */
    fun follow(sessions: List<MacSession>, open: Int, now: Long): List<MacSession> {
        val runs = sessions.firstOrNull()?.end == 0L
        return when {
            open > 0 && !runs -> (listOf(MacSession(now)) + sessions).take(MOST)
            // The phone's clock may have been set back meanwhile.
            open == 0 && runs -> listOf(sessions[0].copy(end = maxOf(now, sessions[0].start))) + sessions.drop(1)
            else -> sessions
        }
    }
}
