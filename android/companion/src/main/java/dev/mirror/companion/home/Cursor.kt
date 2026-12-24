package dev.mirror.companion.home

/** The icon the arrow keys have reached. */
data class Cursor(val area: Area, val index: Int)

/** Start is left, or right in a language that reads from the right. */
enum class Step { Start, End, Up, Down }

/** The lists the arrow keys move through. [page] is the page on screen. */
data class CursorField(
    val gridSize: Int,
    val dockSize: Int,
    val columns: Int,
    val pageSize: Int,
    val page: Int,
)

/** The first key press shows the cursor on the page's first icon, later ones move it. */
fun CursorField.step(cursor: Cursor?, step: Step): Cursor? = when {
    gridSize == 0 && dockSize == 0 -> null
    cursor?.area == Area.Dock && dockSize > 0 -> stepInDock(cursor.index, step)
    gridSize == 0 -> Cursor(Area.Dock, 0)
    cursor?.area != Area.Grid || cursor.index !in 0 until gridSize -> Cursor(Area.Grid, firstOnPage(page))
    else -> stepInGrid(cursor.index, step)
}

/** For a folder: one page, no dock. */
fun stepInFolder(cursor: Cursor?, step: Step, size: Int, columns: Int): Cursor? {
    if (size == 0) return null
    val index = cursor?.takeIf { it.area == Area.Folder }?.index ?: return Cursor(Area.Folder, 0)
    val next = index + when (step) {
        Step.Start -> -1
        Step.End -> 1
        Step.Up -> -columns
        Step.Down -> columns
    }
    return Cursor(Area.Folder, if (next in 0 until size) next else index.coerceIn(0, size - 1))
}

private fun CursorField.firstOnPage(page: Int) = (page * pageSize).coerceIn(0, gridSize - 1)

private fun CursorField.stepInDock(index: Int, step: Step): Cursor = when (step) {
    Step.Start -> Cursor(Area.Dock, (index - 1).coerceAtLeast(0))
    Step.End -> Cursor(Area.Dock, (index + 1).coerceAtMost(dockSize - 1))
    Step.Down -> Cursor(Area.Dock, index.coerceAtMost(dockSize - 1))
    Step.Up -> if (gridSize == 0) Cursor(Area.Dock, index) else {
        val first = firstOnPage(page)
        val last = (first + pageSize - 1).coerceAtMost(gridSize - 1)
        val lastRow = first + (last - first) / columns * columns
        Cursor(Area.Grid, (lastRow + index.coerceAtMost(columns - 1)).coerceAtMost(last))
    }
}

private fun CursorField.stepInGrid(index: Int, step: Step): Cursor {
    val first = index / pageSize * pageSize
    val last = (first + pageSize - 1).coerceAtMost(gridSize - 1)
    val row = (index - first) / columns
    val column = (index - first) % columns
    val next = when (step) {
        Step.End -> when {
            column < columns - 1 && index < last -> index + 1
            first + pageSize < gridSize -> (first + pageSize + row * columns).coerceAtMost(gridSize - 1)
            else -> index
        }
        Step.Start -> when {
            column > 0 -> index - 1
            first > 0 -> first - pageSize + row * columns + columns - 1
            else -> index
        }
        Step.Up -> if (row > 0) index - columns else index
        Step.Down -> when {
            index + columns <= last -> index + columns
            row < (last - first) / columns -> last
            dockSize > 0 -> return Cursor(Area.Dock, column.coerceAtMost(dockSize - 1))
            else -> index
        }
    }
    return Cursor(Area.Grid, next)
}
