package dev.mirror.companion.mac

import android.content.Context
import androidx.core.content.edit

/** What the app remembers about the Mac while neither it nor the helper runs. */
class MacStore(context: Context) {
    private val prefs = context.getSharedPreferences("mac", Context.MODE_PRIVATE)

    var name: String?
        get() = prefs.getString("name", null)
        set(value) = prefs.edit { putString("name", value) }

    var lastSeen: Long
        get() = prefs.getLong("lastSeen", 0)
        set(value) = prefs.edit { putLong("lastSeen", value) }

    /** The user ended the pairing here. */
    var isForgotten: Boolean
        get() = prefs.getBoolean("forgotten", false)
        set(value) = prefs.edit { putBoolean("forgotten", value) }

    var files: List<MovedFile>
        get() = MacLines.files(prefs.getString("files", "").orEmpty())
        set(value) = prefs.edit { putString("files", MacLines.write(value)) }

    var sessions: List<MacSession>
        get() = MacLines.sessions(prefs.getString("sessions", "").orEmpty())
        set(value) = prefs.edit { putString("sessions", MacLines.writeSessions(value)) }

    fun forget() = prefs.edit {
        clear()
        putBoolean("forgotten", true)
    }
}
