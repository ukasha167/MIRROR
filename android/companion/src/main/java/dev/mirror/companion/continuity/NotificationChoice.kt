package dev.mirror.companion.continuity

import android.content.Context
import androidx.core.content.edit

/** The apps whose notifications stay on the phone. All others go to the Mac. */
class NotificationChoice(context: Context) {
    private val prefs = context.getSharedPreferences("notifications", Context.MODE_PRIVATE)

    fun hidden(): Set<String> = prefs.getStringSet(KEY, null).orEmpty().toSet()

    fun set(app: String, goesToMac: Boolean) {
        prefs.edit { putStringSet(KEY, if (goesToMac) hidden() - app else hidden() + app) }
        ContinuityLink.choiceChanged()
    }

    private companion object {
        const val KEY = "hidden"
    }
}
