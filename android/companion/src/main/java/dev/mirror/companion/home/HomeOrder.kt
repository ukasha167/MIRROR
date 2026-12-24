package dev.mirror.companion.home

/** One app of one user of the phone. [component] is "package/class", [profile] Android's serial number for the user. */
data class AppId(val component: String, val profile: Long) {
    val packageName: String get() = component.substringBefore('/')
    val className: String get() = component.substringAfter('/')
}

/** Something with a place on Home: an app or a folder. */
sealed interface HomeItem {
    /** The same for as long as the item exists, and different for every item on Home. */
    val key: String
    val apps: List<AppId>
}

data class AppItem(val app: AppId) : HomeItem {
    override val key: String get() = keyOf(app)
    override val apps: List<AppId> get() = listOf(app)
}

data class FolderItem(val id: Int, val name: String, override val apps: List<AppId>) : HomeItem {
    override val key: String get() = "folder:$id"
}

fun keyOf(app: AppId) = "app:${app.profile}:${app.component}"

enum class Area { Grid, Dock, Folder }

/** A place in a list, counted as if the item that moves there was already taken out. */
data class Spot(val area: Area, val index: Int)

/**
 * The user's order. The grid is one list with no gaps. Pages are cut from it when it is
 * drawn, so the same order works at every window size.
 */
data class HomeOrder(val dock: List<HomeItem> = emptyList(), val grid: List<HomeItem> = emptyList()) {

    val items: List<HomeItem> get() = dock + grid

    fun find(key: String): HomeItem? = items.firstOrNull { it.key == key }

    fun folder(id: Int): FolderItem? = items.firstNotNullOfOrNull { item -> (item as? FolderItem)?.takeIf { it.id == id } }

    fun list(area: Area): List<HomeItem> = when (area) {
        Area.Grid -> grid
        Area.Dock -> dock
        Area.Folder -> emptyList()
    }

    /** Where [key] is now. */
    fun spotOf(key: String): Spot? {
        for (area in listOf(Area.Dock, Area.Grid)) {
            val index = list(area).indexOfFirst { it.key == key }
            if (index >= 0) return Spot(area, index)
        }
        return null
    }

    /** Applies [change] to every item. Null removes the item. */
    fun mapItems(change: (HomeItem) -> HomeItem?) = HomeOrder(dock.mapNotNull(change), grid.mapNotNull(change))

    /**
     * Makes any order legal: each app appears once, a folder holds at least two apps, folder
     * numbers differ, and items that do not fit in the dock go to the front of the grid.
     */
    fun normalized(): HomeOrder {
        val seenApps = HashSet<AppId>()
        val seenFolders = HashSet<Int>()
        var nextId = (items.maxOfOrNull { (it as? FolderItem)?.id ?: 0 } ?: 0) + 1
        val clean = mapItems { item ->
            val apps = item.apps.filter(seenApps::add)
            when {
                apps.isEmpty() -> null
                item is AppItem -> item
                apps.size == 1 -> AppItem(apps[0])
                item is FolderItem -> item.copy(id = if (seenFolders.add(item.id)) item.id else nextId++, apps = apps)
                else -> item
            }
        }
        return HomeOrder(clean.dock.take(DOCK_SIZE), clean.dock.drop(DOCK_SIZE) + clean.grid)
    }

    companion object {
        const val DOCK_SIZE = 5
    }
}
