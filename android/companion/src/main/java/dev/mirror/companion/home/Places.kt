package dev.mirror.companion.home

import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.onGloballyPositioned

/** Where things are on screen now, so that one gesture can start on one page and end on another. */
class Places {
    private class Entry(var coordinates: LayoutCoordinates? = null)

    private val entries = HashMap<String, Entry>()

    fun rect(key: String): Rect? =
        entries[key]?.coordinates?.takeIf { it.isAttached }?.boundsInRoot()?.takeIf { !it.isEmpty }

    /** The key at [point] among those that start with [prefix]. The prefix is not part of the answer. */
    fun keyAt(point: Offset, prefix: String): String? =
        entries.keys.firstOrNull { it.startsWith(prefix) && rect(it)?.contains(point) == true }?.removePrefix(prefix)

    @Composable
    fun track(key: String): Modifier {
        val entry = remember(key) { Entry() }
        DisposableEffect(key) {
            entries[key] = entry
            onDispose { if (entries[key] === entry) entries.remove(key) }
        }
        return Modifier.onGloballyPositioned { entry.coordinates = it }
    }

    companion object {
        const val GRID = "grid"
        const val DOCK = "dock"
        const val PANEL = "panel"

        /** Prefixes: the whole cell of an icon in the grid or dock, in the folder, in the app list. */
        const val CELL = "cell/"
        const val IN_FOLDER = "in/"
        const val RESULT = "result/"

        /** Prefixes of the picture alone, without the name below it: on Home, and in the app list. */
        const val PICTURE = "picture/"
        const val FOUND = "found/"
    }
}

/** What a drop at [point] would do. [page] is the page on screen. */
fun Places.dropAt(point: Offset, state: HomeState, page: Int, rtl: Boolean): DropTarget {
    val dragged = state.drag?.item ?: return DropTarget.Stay
    val dock = rect(Places.DOCK)
    val grid = rect(Places.GRID)
    val shown = state.shown
    return when {
        dock != null && dock.contains(point) -> {
            // The dock's icons are centred, so its cells cover only the icons it has.
            val count = shown.dock.size
            val slot = dock.width / HomeOrder.DOCK_SIZE
            val start = dock.left + (dock.width - slot * count) / 2
            val inside = point.x in start..(start + slot * count)
            val hit = CellGrid(count.coerceAtLeast(1), 1, slot * count, dock.height, rtl).at(point.x - start, 0f)
            val beforeAll = !inside && (point.x < start) != rtl
            when {
                inside -> dropTarget(Area.Dock, shown.dock, dragged, hit.cell, hit.across)
                beforeAll && count > 0 -> dropTarget(Area.Dock, shown.dock, dragged, 0, 0f)
                else -> dropTarget(Area.Dock, shown.dock, dragged, count, 0f)
            }
        }
        grid != null && grid.contains(point) -> {
            val layout = state.layout
            val hit = CellGrid(layout.columns, layout.rows, grid.width, grid.height, rtl)
                .at(point.x - grid.left, point.y - grid.top)
            dropTarget(Area.Grid, shown.grid, dragged, page * layout.pageSize + hit.cell, hit.across)
        }
        else -> DropTarget.Stay
    }
}
