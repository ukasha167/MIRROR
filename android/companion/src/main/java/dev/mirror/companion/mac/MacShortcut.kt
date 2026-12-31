package dev.mirror.companion.mac

import android.content.Context
import android.content.Intent
import androidx.core.content.pm.ShortcutInfoCompat
import androidx.core.content.pm.ShortcutManagerCompat
import androidx.core.graphics.drawable.IconCompat
import dev.mirror.companion.R

/** Puts the Mac with its own name into Android's share sheet. res/xml/shortcuts.xml has the same category. */
object MacShortcut {
    private const val ID = "mac"
    private const val CATEGORY = "dev.mirror.companion.MAC"
    private var shown: String? = null

    fun show(context: Context, name: String) {
        if (name == shown) return
        val shortcut = ShortcutInfoCompat.Builder(context, ID)
            .setShortLabel(name)
            .setLongLived(true)
            .setCategories(setOf(CATEGORY))
            .setIcon(IconCompat.createWithResource(context, R.mipmap.ic_share_mac))
            .setIntent(Intent(Intent.ACTION_VIEW).setClassName(context, "dev.mirror.companion.MainActivity"))
            .build()
        // Android refuses it while the phone is locked after a restart, or after too many changes.
        shown = name.takeIf { runCatching { ShortcutManagerCompat.pushDynamicShortcut(context, shortcut) }.getOrDefault(false) }
    }

    fun remove(context: Context) {
        shown = null
        runCatching { ShortcutManagerCompat.removeLongLivedShortcuts(context, listOf(ID)) }
    }
}
