package dev.mirror.companion.home

import kotlin.math.floor

/** How many icons fit, for one size of the display and one text size. All sizes are in dp. */
data class HomeLayout(val columns: Int, val rows: Int, val iconSize: Int, val labelLines: Int) {
    val pageSize: Int get() = columns * rows

    companion object {
        private const val LABEL_LINE = 17f

        /** Space in a cell besides the icon and its name. */
        private const val CELL_SPACE = 22f

        /** [width] is the whole display, [gridHeight] only the space the grid gets. */
        fun forSize(width: Float, gridHeight: Float, fontScale: Float): HomeLayout {
            val large = fontScale >= 1.3f
            val columns = when {
                width < 480 -> if (large) 3 else 4
                width < 600 -> if (large) 4 else 5
                width < 840 -> if (large) 5 else 6
                else -> if (large) 6 else 8
            }
            val iconSize = if (width < 600) 58 else 64
            val lines = if (large) 2 else 1
            val cell = iconSize + CELL_SPACE + LABEL_LINE * fontScale * lines
            val rows = floor(gridHeight / cell).toInt().coerceIn(1, 7)
            return HomeLayout(columns, rows, iconSize, lines)
        }
    }
}

/** Cuts the grid into pages. There is always at least one page. */
fun <T> pagesOf(items: List<T>, pageSize: Int): List<List<T>> =
    if (items.isEmpty()) listOf(emptyList()) else items.chunked(pageSize.coerceAtLeast(1))

/**
 * The page to stop at when the trackpad goes quiet. A scroll moves at most one page, and a
 * tenth of a page is enough to turn it.
 */
fun pageAfterScroll(startPage: Int, position: Float, pageCount: Int): Int {
    val moved = position - startPage
    val target = when {
        moved > 0.1f -> startPage + 1
        moved < -0.1f -> startPage - 1
        else -> startPage
    }
    return target.coerceIn(0, (pageCount - 1).coerceAtLeast(0))
}
