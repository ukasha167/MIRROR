package dev.mirror.companion.home

// Every change the user can make to the order. A change that is not possible returns the same order.

const val FOLDER_NAME_LIMIT = 40

fun HomeOrder.move(key: String, to: Spot): HomeOrder {
    val item = find(key) ?: return this
    return without(key).insert(item, to) ?: this
}

/** Puts an app from the app list on Home, or moves it there from where it was. */
fun HomeOrder.add(app: AppId, to: Spot): HomeOrder = remove(app).insert(AppItem(app), to) ?: this

/** The app stays in the app list. */
fun HomeOrder.remove(app: AppId): HomeOrder = mapItems { item ->
    when (item) {
        is AppItem -> item.takeIf { it.app != app }
        is FolderItem -> item.copy(apps = item.apps - app)
    }
}.normalized()

/** Moves an item along its own list, for the keyboard and for TalkBack. */
fun HomeOrder.nudge(key: String, by: Int): HomeOrder {
    val spot = spotOf(key) ?: return this
    val target = (spot.index + by).coerceIn(0, list(spot.area).lastIndex)
    return move(key, Spot(spot.area, target))
}

/** Drops an app on another app, which makes a folder, or on a folder, which adds it. */
fun HomeOrder.combine(draggedKey: String, ontoKey: String, folderName: String): HomeOrder {
    val dragged = find(draggedKey) as? AppItem ?: return this
    if (draggedKey == ontoKey || find(ontoKey) == null) return this
    val folderId = (items.maxOfOrNull { (it as? FolderItem)?.id ?: 0 } ?: 0) + 1
    return without(draggedKey).mapItems { item ->
        when {
            item.key != ontoKey -> item
            item is FolderItem -> item.copy(apps = item.apps + dragged.app)
            else -> FolderItem(folderId, cleanFolderName(folderName), item.apps + dragged.app)
        }
    }
}

/** Takes an app out of a folder and puts it at [to], or right after the folder. */
fun HomeOrder.takeOut(folderId: Int, app: AppId, to: Spot? = null): HomeOrder {
    val folder = folder(folderId) ?: return this
    if (app !in folder.apps) return this
    val place = spotOf(folder.key) ?: return this
    val rest = mapItems { item ->
        if (item.key != folder.key) item else folder.copy(apps = folder.apps - app)
    }.normalized()
    val after = Spot(place.area, place.index + 1)
    return rest.insert(AppItem(app), to ?: after)
        ?: rest.insert(AppItem(app), Spot(Area.Grid, 0))
        ?: this
}

fun HomeOrder.moveInFolder(folderId: Int, app: AppId, index: Int): HomeOrder {
    val folder = folder(folderId) ?: return this
    if (app !in folder.apps) return this
    val apps = (folder.apps - app).toMutableList()
    apps.add(index.coerceIn(0, apps.size), app)
    return replaceFolder(folder.copy(apps = apps))
}

fun HomeOrder.renameFolder(folderId: Int, name: String): HomeOrder {
    val folder = folder(folderId) ?: return this
    return replaceFolder(folder.copy(name = cleanFolderName(name)))
}

/** Removes the folder. Its apps take its place, and those that do not fit in the dock go to the grid. */
fun HomeOrder.removeFolder(folderId: Int): HomeOrder {
    val folder = folder(folderId) ?: return this
    fun open(list: List<HomeItem>) = list.flatMap { item ->
        if (item.key == folder.key) folder.apps.map(::AppItem) else listOf(item)
    }
    return HomeOrder(open(dock), open(grid)).normalized()
}

/** One line, no control characters, at most [FOLDER_NAME_LIMIT] characters. */
fun cleanFolderName(name: String): String {
    val line = name.map { if (it.isISOControl()) ' ' else it }.joinToString("").trim()
    if (line.length <= FOLDER_NAME_LIMIT) return line
    val end = if (line[FOLDER_NAME_LIMIT - 1].isHighSurrogate()) FOLDER_NAME_LIMIT - 1 else FOLDER_NAME_LIMIT
    return line.substring(0, end).trim()
}

private fun HomeOrder.replaceFolder(folder: FolderItem) =
    mapItems { if (it.key == folder.key) folder else it }

private fun HomeOrder.without(key: String) = mapItems { item -> item.takeIf { it.key != key } }

private fun HomeOrder.insert(item: HomeItem, to: Spot): HomeOrder? {
    val list = list(to.area).toMutableList()
    list.add(to.index.coerceIn(0, list.size), item)
    return when (to.area) {
        Area.Grid -> copy(grid = list)
        Area.Dock -> if (list.size > HomeOrder.DOCK_SIZE) null else copy(dock = list)
        Area.Folder -> null
    }
}
