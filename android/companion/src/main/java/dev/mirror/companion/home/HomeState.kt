package dev.mirror.companion.home

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.geometry.Offset

/** The icon being dragged. [preview] is the order as it would be if the user let go now. */
data class Drag(val item: HomeItem, val preview: HomeOrder, val folderId: Int? = null, val onto: String? = null)

/** A dropped icon on its way to the place of [targetKey]. */
data class Landing(val item: HomeItem, val targetKey: String)

data class IconMenu(val item: HomeItem, val folderId: Int?, val anchor: String)

enum class HomeMessage { CannotOpen }

/** Everything Home shows and every change to it. The user's order is saved through [save]. */
class HomeState(private val save: (HomeOrder) -> Unit) {
    var apps by mutableStateOf<Map<AppId, AppInfo>>(emptyMap())
        private set
    var order by mutableStateOf(HomeOrder())
        private set
    var drag by mutableStateOf<Drag?>(null)
        private set
    var landing by mutableStateOf<Landing?>(null)
        private set
    var menu by mutableStateOf<IconMenu?>(null)
        private set
    var folderId by mutableStateOf<Int?>(null)
        private set
    /** What to look for in the app list. Empty: it shows every app. Null: it is closed. */
    var query by mutableStateOf<String?>(null)
        private set
    /** The search field has the keyboard. */
    var typing by mutableStateOf(false)
        private set
    /** The app that Enter opens. -1: none. */
    var result by mutableStateOf(-1)
        private set

    /** In the coordinates of the whole screen. */
    var dragPosition by mutableStateOf(Offset.Zero)
    var pressed by mutableStateOf<String?>(null)
    var cursor by mutableStateOf<Cursor?>(null)
    var message by mutableStateOf<HomeMessage?>(null)
    var layout by mutableStateOf(HomeLayout(4, 5, 58, 1))

    val shown: HomeOrder get() = drag?.preview ?: order
    val folder: FolderItem? get() = folderId?.let(shown::folder)
    val results: List<AppInfo>
        get() = if (query.isNullOrBlank()) apps.values.toList().byName() else AppSearch.find(query.orEmpty(), apps.values.toList())
    val covered: Boolean get() = query != null || folder != null

    /** Shows [installed] in the order [arranged], and saves it if that is news. */
    fun show(installed: InstalledApps, arranged: HomeOrder, saved: HomeOrder?) {
        cancelDrag()
        // Apps of a profile that could not be read keep the name they had.
        apps = apps.filterKeys { it.profile in installed.unreadProfiles } + installed.apps.associateBy { it.id }
        order = arranged
        if (arranged != saved) save(arranged)
    }

    fun change(edit: (HomeOrder) -> HomeOrder) {
        val next = edit(order)
        if (next == order) return
        order = next
        save(next)
    }

    fun openFolder(id: Int) {
        folderId = id
        cursor = null
    }

    fun openMenu(item: HomeItem, anchor: String) {
        menu = IconMenu(item, folderId, anchor)
    }

    fun closeMenu() {
        menu = null
    }

    fun openList() {
        folderId = null
        cursor = null
        query = ""
        result = -1
    }

    fun closeList() {
        query = null
        typing = false
    }

    fun search(text: String) {
        openList()
        query = text
        typing = true
        if (text.isNotBlank()) result = 0
    }

    fun selectResult(by: Int) {
        result = if (result < 0) 0 else (result + by).coerceIn(0, results.lastIndex.coerceAtLeast(0))
    }

    /** Closes the top layer. False when only the icons are left. */
    fun closeOne(): Boolean {
        when {
            drag != null -> cancelDrag()
            menu != null -> menu = null
            query != null -> closeList()
            folderId != null -> folderId = null
            cursor != null -> cursor = null
            else -> return false
        }
        return true
    }

    fun closeAll() {
        while (closeOne()) Unit
        pressed = null
        message = null
    }

    fun startDrag(item: HomeItem, at: Offset) {
        landing = null
        menu = null
        cursor = null
        dragPosition = at
        // An app from the list goes to the end of Home until the pointer finds it a place.
        val isNew = query != null && item is AppItem && order.find(item.key) == null
        drag = Drag(item, if (isNew) order.add(item.apps.first(), Spot(Area.Grid, order.grid.size)) else order, folderId)
        closeList()
    }

    /** Reorders inside the open folder. */
    fun dragInFolder(index: Int) {
        val now = drag ?: return
        val id = now.folderId ?: return
        drag = now.copy(preview = now.preview.moveInFolder(id, now.item.apps.first(), index))
    }

    /** The dragged app has left the folder's panel, so the folder closes and the drag goes on. */
    fun dragOutOfFolder() {
        val now = drag ?: return
        val id = now.folderId ?: return
        folderId = null
        drag = now.copy(preview = now.preview.takeOut(id, now.item.apps.first()), folderId = null)
    }

    fun dragOver(target: DropTarget) {
        val now = drag ?: return
        drag = when (target) {
            is DropTarget.Insert -> now.copy(preview = now.preview.move(now.item.key, target.spot), onto = null)
            is DropTarget.Onto -> now.copy(onto = target.key)
            DropTarget.Stay -> now.copy(onto = null)
        }
    }

    fun drop() {
        val now = drag ?: return
        val onto = now.onto
        val next = if (onto == null) now.preview else now.preview.combine(now.item.key, onto, "")
        // The icon flies to the item that holds it now: itself, or the folder it joined.
        val target = next.items.firstOrNull { now.folderId == null && now.item.apps.first() in it.apps }
        drag = null
        landing = Landing(now.item, target?.key ?: now.item.key)
        change { next }
    }

    fun cancelDrag() {
        drag = null
        landing = null
    }

    fun landed() {
        landing = null
    }
}
