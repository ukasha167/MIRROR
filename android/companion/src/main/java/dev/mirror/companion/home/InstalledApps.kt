package dev.mirror.companion.home

import java.text.Collator

/** What Home needs to know about an app to draw and find it. */
data class AppInfo(
    val id: AppId,
    val label: String,
    /** The name for TalkBack. For a work app Android adds the word "Work" in the user's language. */
    val spokenLabel: String = label,
    /** Android has paused the app, for example because the work profile is off. */
    val paused: Boolean = false,
)

/** The apps on the phone. [unreadProfiles] exist, but Android did not list their apps this time. */
data class InstalledApps(val apps: List<AppInfo>, val unreadProfiles: Set<Long> = emptySet())

/** Which apps the user opens most. Null when Mirror has no usage access. */
fun interface AppUsage {
    fun packagesByUse(): List<String>?
}

/** By name, in the order of the user's language. */
fun List<AppInfo>.byName(collator: Collator = Collator.getInstance()): List<AppInfo> =
    sortedWith { a, b ->
        collator.compare(a.label, b.label).takeIf { it != 0 } ?: a.id.component.compareTo(b.id.component)
    }

/**
 * The order on the first run: most used first, or by name when [usedPackages] is null.
 * The dock gets the most used apps, or [usual] (phone, messages, browser, camera).
 */
fun firstOrder(installed: InstalledApps, usedPackages: List<String>?, usual: List<String> = emptyList()): HomeOrder {
    val named = installed.apps.byName()
    val rank = usedPackages.orEmpty().withIndex().associate { (index, name) -> name to index }
    // A stable sort, so apps without a rank stay sorted by name.
    val sorted = named.sortedBy { rank[it.id.packageName] ?: Int.MAX_VALUE }
    val dockPackages = usedPackages?.takeIf { it.isNotEmpty() } ?: usual
    val dock = dockPackages.distinct()
        // The personal copy of an app has a lower profile number than the work copy.
        .mapNotNull { name -> named.filter { it.id.packageName == name }.minByOrNull { it.id.profile } }
        .take(HomeOrder.DOCK_SIZE)
    return HomeOrder(dock.map { AppItem(it.id) }, (sorted - dock.toSet()).map { AppItem(it.id) }).normalized()
}

/**
 * Brings the user's order up to date with the phone.
 *
 * - A removed app leaves, everything else keeps its place.
 * - An update that renames an app's start screen keeps the app's place.
 * - A new app goes to the end of the grid.
 * - Apps of a profile that could not be read stay.
 */
fun HomeOrder.reconcile(installed: InstalledApps): HomeOrder {
    val present = installed.apps.mapTo(HashSet()) { it.id }
    val known = items.flatMapTo(HashSet()) { it.apps }
    val added = installed.apps.byName().map { it.id }.filterTo(LinkedHashSet()) { it !in known }

    fun current(app: AppId): AppId? {
        if (app in present || app.profile in installed.unreadProfiles) return app
        val renamed = added.firstOrNull { it.packageName == app.packageName && it.profile == app.profile }
        return renamed?.also(added::remove)
    }

    val updated = mapItems { item ->
        when (item) {
            is AppItem -> current(item.app)?.let(::AppItem)
            is FolderItem -> item.copy(apps = item.apps.mapNotNull(::current))
        }
    }
    return updated.copy(grid = updated.grid + added.map(::AppItem)).normalized()
}
