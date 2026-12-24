package dev.mirror.companion.home

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class HomeGeometryTest {
    @Test fun columnsFollowTheWidth() {
        assertEquals(4, HomeLayout.forSize(412f, 600f, 1f).columns)
        assertEquals(6, HomeLayout.forSize(700f, 600f, 1f).columns)
        assertEquals(8, HomeLayout.forSize(1000f, 600f, 1f).columns)
    }

    @Test fun largeTextGetsMoreRoom() {
        val normal = HomeLayout.forSize(412f, 600f, 1f)
        val large = HomeLayout.forSize(412f, 600f, 2f)
        assertTrue(large.columns < normal.columns && large.rows < normal.rows)
        assertEquals(2, large.labelLines)
    }

    @Test fun aTinyWindowStillHasOneRow() = assertEquals(1, HomeLayout.forSize(300f, 20f, 1f).rows)

    @Test fun pages() {
        assertEquals(listOf(listOf(1, 2), listOf(3)), pagesOf(listOf(1, 2, 3), 2))
        assertEquals(1, pagesOf(emptyList<Int>(), 4).size)
    }

    @Test fun aScrollTurnsOnePageAtMost() {
        assertEquals(1, pageAfterScroll(1, 1.05f, 5))
        assertEquals(2, pageAfterScroll(1, 1.2f, 5))
        assertEquals(2, pageAfterScroll(1, 3.9f, 5))
        assertEquals(0, pageAfterScroll(1, 0.8f, 5))
        assertEquals(0, pageAfterScroll(0, -0.5f, 5))
        assertEquals(4, pageAfterScroll(4, 4.5f, 5))
    }

    @Test fun aSlantedScrollKeepsTheWayItBegan() {
        val axis = ScrollAxis()
        // More down than across in the middle: the page must not turn back.
        assertEquals(listOf(3f, 2f, 3f), listOf(
            axis.along(3f, -1f, isFirst = true), axis.along(2f, -4f, isFirst = false), axis.along(3f, -1f, isFirst = false),
        ))
        assertEquals(-2f, axis.along(1f, -2f, isFirst = true))
    }

    @Test fun cellsCountFromTheReadingSide() {
        val left = CellGrid(4, 2, 400f, 200f, rtl = false)
        assertEquals(CellGrid.Hit(5, 0.5f), left.at(150f, 150f))
        assertEquals(6, left.copy(rtl = true).at(150f, 150f).cell)
        assertEquals(7, left.at(9999f, 9999f).cell)
        assertEquals(0, left.at(-5f, -5f).cell)
        assertEquals(0, CellGrid(4, 2, 0f, 0f, false).at(1f, 1f).cell)
    }

    private val shown = apps("abcd")
    private fun grid(dragged: HomeItem, index: Int, across: Float) = dropTarget(Area.Grid, shown, dragged, index, across)

    @Test fun theMiddleJoinsAndTheSidesInsert() {
        assertEquals(DropTarget.Onto(app("c").key), grid(app("a"), 2, 0.5f))
        assertEquals(DropTarget.Insert(Spot(Area.Grid, 1)), grid(app("a"), 2, 0.1f))
        assertEquals(DropTarget.Insert(Spot(Area.Grid, 2)), grid(app("a"), 2, 0.9f))
        assertEquals(DropTarget.Insert(Spot(Area.Grid, 0)), grid(app("d"), 0, 0.1f))
        assertEquals(DropTarget.Stay, grid(app("b"), 1, 0.5f))
        assertEquals(DropTarget.Stay, grid(app("a"), 1, 0.1f))
    }

    @Test fun theTargetGivesTheOrderItPromises() {
        val order = HomeOrder(grid = shown)
        val target = grid(app("a"), 2, 0.9f) as DropTarget.Insert
        assertEquals("bcad", order.move(app("a").key, target.spot).grid.text())
    }

    @Test fun foldersOnlyInsert() {
        assertEquals(DropTarget.Insert(Spot(Area.Grid, 2)), grid(folder(1, "xy"), 1, 0.6f))
    }

    @Test fun emptyCellsMeanTheEnd() {
        assertEquals(DropTarget.Insert(Spot(Area.Grid, 3)), grid(app("a"), 9, 0.5f))
        assertEquals(DropTarget.Stay, grid(app("d"), 9, 0.5f))
        assertEquals(DropTarget.Insert(Spot(Area.Grid, 0)), dropTarget(Area.Grid, emptyList(), app("a"), 0, 0f))
    }

    @Test fun aFullDockOnlyJoins() {
        val full = apps("vwxyz")
        assertEquals(DropTarget.Stay, dropTarget(Area.Dock, full, app("a"), 1, 0.1f))
        assertEquals(DropTarget.Onto(app("w").key), dropTarget(Area.Dock, full, app("a"), 1, 0.5f))
        assertEquals(DropTarget.Insert(Spot(Area.Dock, 1)), dropTarget(Area.Dock, full, app("v"), 1, 0.9f))
    }
}
