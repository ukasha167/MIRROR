package dev.mirror.companion.home

import android.content.pm.ShortcutInfo
import android.graphics.Rect as AndroidRect
import android.view.View
import androidx.compose.ui.geometry.Rect
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlin.math.roundToInt

/** What a click does. Opens apps from the icon's place on screen, so they grow out of it. */
class HomeActions(
    private val state: HomeState,
    private val places: Places,
    private val apps: PhoneApps,
    private val view: View,
) {
    /** Opens an app, or shows what is in a folder. */
    fun open(item: HomeItem) {
        when (item) {
            is AppItem -> launch(item.app)
            is FolderItem -> state.openFolder(item.id)
        }
    }

    fun launch(app: AppId) {
        state.message = if (apps.open(app, from(app), view)) null else HomeMessage.CannotOpen
    }

    fun openInNewWindow(app: AppId) {
        val sent = NewWindow.link?.open(app) ?: false
        state.message = if (sent) null else HomeMessage.NoNewWindow
    }

    suspend fun shortcuts(app: AppId): List<ShortcutInfo> = withContext(Dispatchers.IO) { apps.shortcuts(app) }

    fun openShortcut(app: AppId, shortcut: ShortcutInfo) {
        state.message = if (apps.openShortcut(app, shortcut, from(app), view)) null else HomeMessage.CannotOpen
    }

    fun openCursor() {
        itemAt(state.cursor)?.let(::open)
    }

    fun openResult() {
        state.results.getOrNull(state.result)?.let { launch(it.id) }
    }

    fun menuAtCursor() {
        val item = itemAt(state.cursor) ?: return
        state.openMenu(item, (if (state.folder == null) Places.CELL else Places.IN_FOLDER) + item.key)
    }

    private fun itemAt(cursor: Cursor?): HomeItem? = when (cursor?.area) {
        null -> null
        Area.Folder -> state.folder?.apps?.getOrNull(cursor.index)?.let(::AppItem)
        else -> state.shown.list(cursor.area).getOrNull(cursor.index)
    }

    private fun from(app: AppId): AndroidRect {
        val rect = places.rect(Places.PICTURE + keyOf(app))
            ?: places.rect(Places.RESULT + keyOf(app))
            ?: Rect(0f, 0f, view.width.toFloat(), view.height.toFloat())
        return AndroidRect(rect.left.roundToInt(), rect.top.roundToInt(), rect.right.roundToInt(), rect.bottom.roundToInt())
    }
}
