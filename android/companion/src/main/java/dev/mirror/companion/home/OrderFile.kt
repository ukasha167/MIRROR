package dev.mirror.companion.home

import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.net.URLDecoder
import java.net.URLEncoder

/**
 * The saved order as text, UTF-8, one entry on each line:
 *
 *     mirror-home 2                  name and version of the format
 *     dock                           the lines below are in the dock
 *     app <profile> <package/class>
 *     grid                           the lines below are in the grid
 *     folder <number> <name>         the name is URL encoded, and may be empty
 *     in <profile> <package/class>   an app in the folder above
 *
 * A line that cannot be read is skipped and the rest is kept. An `in` line with no folder
 * above it becomes a plain app.
 *
 * Version 1 is from the time when every app was on Home. Of its grid only the folders were the user's
 * own work, so the plain apps there are left out: they are in the app list. Other versions are not read.
 */
object OrderFormat {
    private const val HEADER = "mirror-home 2"
    private const val EVERY_APP = "mirror-home 1"
    private const val MAX_COMPONENT = 512
    private val COMPONENT = Regex("[A-Za-z0-9_.]+/[^\\s/\\p{Cntrl}]+")

    fun write(order: HomeOrder): String = buildString {
        appendLine(HEADER)
        appendLine("dock")
        order.dock.forEach { writeItem(it) }
        appendLine("grid")
        order.grid.forEach { writeItem(it) }
    }

    private fun StringBuilder.writeItem(item: HomeItem) {
        when (item) {
            is AppItem -> appendLine("app ${item.app.profile} ${item.app.component}")
            is FolderItem -> {
                appendLine("folder ${item.id} ${URLEncoder.encode(item.name, "UTF-8")}")
                item.apps.forEach { appendLine("in ${it.profile} ${it.component}") }
            }
        }
    }

    /** Null when the text is not an order this version can read. */
    fun read(text: String): HomeOrder? {
        val lines = text.lineSequence().iterator()
        val header = if (lines.hasNext()) lines.next().trim() else ""
        if (header != HEADER && header != EVERY_APP) return null
        val dock = mutableListOf<HomeItem>()
        val grid = mutableListOf<HomeItem>()
        var list = grid
        var inFolder = false
        for (line in lines) {
            val parts = line.trim().split(' ')
            val app = if (parts[0] == "app" || parts[0] == "in") readApp(parts) else null
            val folder = if (parts[0] == "folder") readFolder(parts) else null
            val last = list.lastOrNull()
            when {
                parts[0] == "dock" -> list = dock
                parts[0] == "grid" -> list = grid
                folder != null -> list += folder
                app == null -> Unit
                parts[0] == "in" && inFolder && last is FolderItem ->
                    list[list.lastIndex] = last.copy(apps = last.apps + app)
                else -> list += AppItem(app)
            }
            // One bad app inside a folder must not push the apps after it out of the folder.
            inFolder = folder != null || (inFolder && parts[0] == "in")
        }
        val order = HomeOrder(dock, grid).normalized()
        return if (header == EVERY_APP) order.copy(grid = order.grid.filterIsInstance<FolderItem>()) else order
    }

    private fun readApp(parts: List<String>): AppId? {
        if (parts.size != 3) return null
        val profile = parts[1].toLongOrNull()?.takeIf { it >= 0 } ?: return null
        return parts[2].takeIf { it.length <= MAX_COMPONENT && COMPONENT.matches(it) }?.let { AppId(it, profile) }
    }

    private fun readFolder(parts: List<String>): FolderItem? {
        // A number near the top of the range would leave no room for the next folder.
        val id = parts.getOrNull(1)?.toIntOrNull()?.takeIf { it in 0..1_000_000 } ?: return null
        val name = try {
            URLDecoder.decode(parts.getOrNull(2).orEmpty(), "UTF-8")
        } catch (_: IllegalArgumentException) {
            ""
        }
        return FolderItem(id, cleanFolderName(name), emptyList())
    }
}

/** Keeps the order in one small file. A write that stops half way leaves the old file as it was. */
class OrderStore(private val file: File) {

    /** Null on the first run and when the file cannot be used. */
    fun load(): HomeOrder? = try {
        if (file.length() in 1..MAX_BYTES) OrderFormat.read(file.readText()) else null
    } catch (_: IOException) {
        null
    }

    @Throws(IOException::class)
    fun save(order: HomeOrder) {
        val next = File(file.path + ".new")
        FileOutputStream(next).use {
            it.write(OrderFormat.write(order).toByteArray())
            it.fd.sync()
        }
        if (!next.renameTo(file)) throw IOException("Could not replace ${file.name} with ${next.name}")
    }

    private companion object {
        const val MAX_BYTES = 1L shl 20
    }
}
