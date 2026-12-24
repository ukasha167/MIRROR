package dev.mirror.companion.home

/** What happens if the dragged icon is dropped where the pointer is now. */
sealed interface DropTarget {
    data class Insert(val spot: Spot) : DropTarget
    data class Onto(val key: String) : DropTarget
    data object Stay : DropTarget
}

/**
 * A row or grid of equal cells. [x] and [y] in [at] start at its top left corner. Cells are
 * counted from the side where reading starts, so from the right when [rtl] is true.
 */
data class CellGrid(val columns: Int, val rows: Int, val width: Float, val height: Float, val rtl: Boolean) {

    /** [across] is where the pointer is inside the cell, 0 where reading starts and 1 at the other side. */
    data class Hit(val cell: Int, val across: Float)

    fun at(x: Float, y: Float): Hit {
        if (width <= 0 || height <= 0) return Hit(0, 0f)
        val along = ((if (rtl) width - x else x) / width * columns).coerceIn(0f, columns - 0.001f)
        val row = (y / height * rows).toInt().coerceIn(0, rows - 1)
        return Hit(row * columns + along.toInt(), along - along.toInt())
    }
}

/**
 * The middle half of an icon's cell joins the two icons, the sides put the dragged icon before
 * or after it. [shown] is the list as drawn now, which may already hold the dragged item.
 */
fun dropTarget(area: Area, shown: List<HomeItem>, dragged: HomeItem, index: Int, across: Float): DropTarget {
    val from = shown.indexOfFirst { it.key == dragged.key }
    val others = if (from >= 0) shown.size - 1 else shown.size
    val full = area == Area.Dock && others >= HomeOrder.DOCK_SIZE
    val under = shown.getOrNull(index)
        ?: return if (full || from == shown.lastIndex && from >= 0) DropTarget.Stay else DropTarget.Insert(Spot(area, others))
    if (under.key == dragged.key) return DropTarget.Stay
    if (dragged is AppItem && across in 0.25f..0.75f) return DropTarget.Onto(under.key)
    if (full) return DropTarget.Stay
    val before = if (from in 0 until index) index - 1 else index
    val spot = if (across < 0.5f) before else before + 1
    return if (spot == from) DropTarget.Stay else DropTarget.Insert(Spot(area, spot))
}
