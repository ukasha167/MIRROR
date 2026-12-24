package dev.mirror.companion.home

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class SearchAndCursorTest {
    private fun find(query: String, vararg names: String) =
        AppSearch.find(query, names.map { AppInfo(id(it), it) }).map { it.label }

    @Test fun bestMatchesComeFirst() {
        assertEquals(
            listOf("Maps", "Google Maps", "My App Store", "Bitmap"),
            find("ma", "Bitmap", "My App Store", "Google Maps", "Maps", "Clock"),
        )
    }

    @Test fun lettersWithoutAccentsMatch() {
        assertEquals(listOf("Téléphone"), find("tele", "Téléphone", "Clock"))
        assertEquals(listOf("Telephone"), find("TÉL", "Telephone"))
    }

    @Test fun otherScriptsMatch() = assertEquals(listOf("کیمرا"), find("کیم", "کیمرا", "Clock"))

    @Test fun nothingTypedFindsNothing() = assertEquals(emptyList<String>(), find("  ", "Clock"))

    @Test fun aNameOfTwoWordsMatches() = assertEquals(listOf("Google Maps"), find("google m", "Google Maps", "Google"))

    // Two pages of 4 columns and 2 rows. The second page holds 8 to 13, its last row 12 and 13.
    private val field = CursorField(gridSize = 14, dockSize = 3, columns = 4, pageSize = 8, page = 0)
    private fun grid(index: Int) = Cursor(Area.Grid, index)
    private fun dock(index: Int) = Cursor(Area.Dock, index)

    @Test fun theFirstPressShowsTheCursorOnThisPage() {
        assertEquals(grid(0), field.step(null, Step.Down))
        assertEquals(grid(8), field.copy(page = 1).step(null, Step.End))
        assertNull(CursorField(0, 0, 4, 8, 0).step(null, Step.End))
        assertEquals(dock(0), CursorField(0, 2, 4, 8, 0).step(null, Step.End))
    }

    @Test fun rightAndLeftCrossPages() {
        assertEquals(grid(8), field.step(grid(3), Step.End))
        assertEquals(grid(12), field.step(grid(7), Step.End))
        assertEquals(grid(3), field.step(grid(8), Step.Start))
        assertEquals(grid(7), field.step(grid(12), Step.Start))
        assertEquals(grid(0), field.step(grid(0), Step.Start))
        assertEquals(grid(13), field.step(grid(13), Step.End))
    }

    @Test fun upAndDownReachTheDock() {
        assertEquals(grid(5), field.step(grid(1), Step.Down))
        assertEquals(dock(2), field.step(grid(7), Step.Down))
        assertEquals(grid(13), field.step(grid(11), Step.Down))
        assertEquals(grid(4), field.step(dock(0), Step.Up))
        assertEquals(grid(13), field.copy(page = 1).step(dock(2), Step.Up))
        assertEquals(grid(1), field.step(grid(1), Step.Up))
    }

    @Test fun movesInAFolder() {
        val start = stepInFolder(null, Step.End, 5, 3)
        assertEquals(Cursor(Area.Folder, 0), start)
        assertEquals(Cursor(Area.Folder, 3), stepInFolder(start, Step.Down, 5, 3))
        assertEquals(Cursor(Area.Folder, 0), stepInFolder(start, Step.Start, 5, 3))
        assertNull(stepInFolder(null, Step.End, 0, 3))
    }
}
