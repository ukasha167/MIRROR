package dev.mirror.companion.home

import android.app.ActivityOptions
import android.content.ActivityNotFoundException
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.LauncherApps
import android.content.pm.LauncherApps.ShortcutQuery
import android.content.pm.ShortcutInfo
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Rect
import android.os.UserHandle
import android.os.UserManager
import android.util.Log
import android.view.View

/** Reads and opens the phone's apps through Android's LauncherApps, for every profile Mirror may see. */
class PhoneApps(private val context: Context) {
    private val launcher: LauncherApps = context.getSystemService(LauncherApps::class.java)
    private val users: UserManager = context.getSystemService(UserManager::class.java)

    fun installed(): InstalledApps {
        val apps = mutableListOf<AppInfo>()
        val unread = mutableSetOf<Long>()
        for (user in launcher.profiles) {
            val profile = users.getSerialNumberForUser(user)
            val found = try {
                launcher.getActivityList(null, user)
            } catch (e: SecurityException) {
                Log.w(TAG, "Android did not list the apps of profile $profile", e)
                emptyList()
            }
            if (found.isEmpty()) unread += profile
            found.mapTo(apps) { activity ->
                val label = activity.label.toString()
                AppInfo(
                    id = AppId("${activity.componentName.packageName}/${activity.componentName.className}", profile),
                    label = label,
                    spokenLabel = context.packageManager.getUserBadgedLabel(label, user).toString(),
                    paused = activity.applicationInfo.flags and ApplicationInfo.FLAG_SUSPENDED != 0,
                )
            }
        }
        return InstalledApps(apps, unread)
    }

    /** Calls [onChange] on the main thread when an app comes, goes or changes. Returns how to stop. */
    fun watch(onChange: () -> Unit): () -> Unit {
        val callback = object : LauncherApps.Callback() {
            override fun onPackageRemoved(name: String?, user: UserHandle?) = onChange()
            override fun onPackageAdded(name: String?, user: UserHandle?) = onChange()
            override fun onPackageChanged(name: String?, user: UserHandle?) = onChange()
            override fun onPackagesAvailable(names: Array<out String>?, user: UserHandle?, replacing: Boolean) = onChange()
            override fun onPackagesUnavailable(names: Array<out String>?, user: UserHandle?, replacing: Boolean) = onChange()
            override fun onPackagesSuspended(names: Array<out String>?, user: UserHandle?) = onChange()
            override fun onPackagesUnsuspended(names: Array<out String>?, user: UserHandle?) = onChange()
        }
        launcher.registerCallback(callback)
        return { launcher.unregisterCallback(callback) }
    }

    /** The icon at exactly [size] pixels, with the work badge if it has one. Call it off the main thread. */
    fun icon(app: AppId, size: Int): Bitmap? {
        val user = users.getUserForSerialNumber(app.profile) ?: return null
        return try {
            val intent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER).setComponent(app.toComponent())
            val activity = launcher.resolveActivity(intent, user) ?: return null
            // Android's icons are 48 dp, so this is the density whose icon is at least [size] pixels.
            val density = (size * 160 / 48).coerceIn(160, 640)
            val icon = activity.getBadgedIcon(density) ?: return null
            Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888).also {
                icon.setBounds(0, 0, size, size)
                icon.draw(Canvas(it))
            }
        } catch (e: SecurityException) {
            Log.w(TAG, "No icon for ${app.component}", e)
            null
        }
    }

    /** Opens the app on the display [view] is on. False when Android refuses. */
    fun open(app: AppId, from: Rect, view: View): Boolean = start(app) { user ->
        launcher.startMainActivity(app.toComponent(), user, from, options(from, view))
    }

    /** Android gives shortcuts only to the phone's default home app, so this is empty on most phones. */
    fun shortcuts(app: AppId): List<ShortcutInfo> {
        val user = users.getUserForSerialNumber(app.profile) ?: return emptyList()
        return try {
            if (!launcher.hasShortcutHostPermission()) return emptyList()
            val query = ShortcutQuery().setPackage(app.packageName).setActivity(app.toComponent())
                .setQueryFlags(ShortcutQuery.FLAG_MATCH_DYNAMIC or ShortcutQuery.FLAG_MATCH_MANIFEST)
            launcher.getShortcuts(query, user).orEmpty().filter { it.isEnabled }.sortedBy { it.rank }.take(MAX_SHORTCUTS)
        } catch (e: SecurityException) {
            Log.w(TAG, "No shortcuts for ${app.component}", e)
            emptyList()
        } catch (e: IllegalStateException) {
            Log.w(TAG, "The profile of ${app.component} is locked", e)
            emptyList()
        }
    }

    fun openShortcut(app: AppId, shortcut: ShortcutInfo, from: Rect, view: View): Boolean = start(app) {
        launcher.startShortcut(shortcut, from, options(from, view))
    }

    private fun start(app: AppId, block: (UserHandle) -> Unit): Boolean {
        val user = users.getUserForSerialNumber(app.profile) ?: return false
        return try {
            block(user)
            true
        } catch (e: ActivityNotFoundException) {
            Log.w(TAG, "${app.component} is gone", e)
            false
        } catch (e: SecurityException) {
            Log.w(TAG, "Android did not open ${app.component}", e)
            false
        } catch (e: IllegalStateException) {
            Log.w(TAG, "${app.component} cannot open now", e)
            false
        }
    }

    /** The app grows out of its icon, on the same display as Home. */
    private fun options(from: Rect, view: View) = view.display?.let { display ->
        ActivityOptions.makeScaleUpAnimation(view, from.left, from.top, from.width(), from.height())
            .setLaunchDisplayId(display.displayId)
            .toBundle()
    } ?: throw IllegalStateException("Home is not on a display, so there is none to open the app on")

    private fun AppId.toComponent() = ComponentName(packageName, className)

    private companion object {
        const val TAG = "MirrorHome"
        const val MAX_SHORTCUTS = 5
    }
}
