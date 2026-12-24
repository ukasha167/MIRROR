package dev.mirror.companion.home

import android.app.Activity
import android.app.ActivityManager
import android.hardware.display.DisplayManager

/**
 * Each display has its own Home, opened with the address `mirror-home:<display id>`. The helper on
 * the phone (`HomeLauncher.java`) makes it.
 */
private const val SCHEME = "mirror-home:"

/** The display in [address], or null when it names none. */
internal fun displayOf(address: String?): Int? =
    address?.takeIf { it.startsWith(SCHEME) }?.removePrefix(SCHEME)?.toIntOrNull()

/** Removes the Homes of displays that are gone. They are hidden, behind the phone's own home screen. */
internal fun closeStaleHomes(home: Activity) {
    val displays = home.getSystemService(DisplayManager::class.java)
    for (task in home.getSystemService(ActivityManager::class.java).appTasks) {
        val info = task.taskInfo ?: continue
        val intent = info.baseIntent
        if (info.taskId == home.taskId || intent.component != home.componentName) continue
        val display = displayOf(intent.dataString)
        if (display == null || displays.getDisplay(display) == null) task.finishAndRemoveTask()
    }
}
