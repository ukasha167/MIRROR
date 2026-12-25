package dev.mirror.companion.home

import org.junit.Assert.assertEquals
import org.junit.Assert.assertSame
import org.junit.Test

internal fun id(name: String, profile: Long = 0) = AppId("com.$name/.Main", profile)
internal fun app(name: String, profile: Long = 0) = AppItem(id(name, profile))
internal fun apps(names: String) = names.map { app(it.toString()) }
internal fun folder(number: Int, names: String, title: String = "F") = FolderItem(number, title, names.map { id(it.toString()) })

/** "ab[cd]" for a grid with a, b and a folder of c and d. */
internal fun List<HomeItem>.text() = joinToString("") { item ->
    val names = item.apps.joinToString("") { it.packageName.removePrefix("com.") }
    if (item is FolderItem) "[$names]" else names
}

class HomeEditsTest {
    private val order = HomeOrder(dock = apps("xy"), grid = apps("abcd"))
    private fun key(name: String) = app(name).key

    @Test fun movesInsideTheGrid() {
        assertEquals("bcad", order.move(key("a"), Spot(Area.Grid, 2)).grid.text())
        assertEquals("dabc", order.move(key("d"), Spot(Area.Grid, 0)).grid.text())
        assertEquals("bcda", order.move(key("a"), Spot(Area.Grid, 99)).grid.text())
    }

    @Test fun movesBetweenGridAndDock() {
        val moved = order.move(key("b"), Spot(Area.Dock, 1))
        assertEquals("xby", moved.dock.text())
        assertEquals("acd", moved.grid.text())
        assertEquals("axbcd", order.move(key("x"), Spot(Area.Grid, 1)).grid.text())
    }

    @Test fun aFullDockTakesNoMore() {
        val full = HomeOrder(apps("vwxyz"), apps("ab"))
        assertSame(full, full.move(key("a"), Spot(Area.Dock, 0)))
        assertEquals("wxyzv", full.move(key("v"), Spot(Area.Dock, 4)).dock.text())
    }

    @Test fun appsComeFromTheListAndGoBackToIt() {
        assertEquals("abncd", order.add(id("n"), Spot(Area.Grid, 2)).grid.text())
        assertEquals("xyn", order.add(id("n"), Spot(Area.Dock, 9)).dock.text())
        // An app has one place.
        assertEquals("bcda", order.add(id("a"), Spot(Area.Grid, 9)).grid.text())
        val folder = HomeOrder(grid = listOf(folder(1, "abc")))
        assertEquals("[bc]a", folder.add(id("a"), Spot(Area.Grid, 1)).grid.text())
        val full = HomeOrder(apps("vwxyz"))
        assertSame(full, full.add(id("a"), Spot(Area.Dock, 0)))
        assertEquals("acd", order.remove(id("b")).grid.text())
        assertEquals("y", order.remove(id("x")).dock.text())
        assertEquals("ac", folder.remove(id("b")).grid[0].apps.map(::AppItem).text())
    }

    @Test fun unknownItemsChangeNothing() {
        assertSame(order, order.move("app:0:none", Spot(Area.Grid, 0)))
        assertSame(order, order.combine("app:0:none", key("a"), ""))
        assertSame(order, order.combine(key("a"), key("a"), ""))
        assertSame(order, order.renameFolder(7, "x"))
        assertSame(order, order.takeOut(7, id("a")))
    }

    @Test fun nudgeStopsAtTheEnds() {
        assertEquals("bacd", order.nudge(key("a"), 1).grid.text())
        assertEquals("abcd", order.nudge(key("a"), -1).grid.text())
        assertEquals("yx", order.nudge(key("x"), 1).dock.text())
    }

    @Test fun droppingAnAppOnAnAppMakesAFolder() {
        val made = order.combine(key("d"), key("b"), "Folder")
        assertEquals("a[bd]c", made.grid.text())
        assertEquals("a[bdx]c", made.combine(key("x"), "folder:1", "").grid.text())
        assertEquals("[xa]y", order.combine(key("a"), key("x"), "").dock.text())
    }

    @Test fun aFolderCannotGoIntoAFolder() {
        val two = HomeOrder(grid = listOf(folder(1, "ab"), folder(2, "cd")))
        assertSame(two, two.combine("folder:1", "folder:2", ""))
    }

    @Test fun newFoldersGetTheirOwnNumber() {
        val two = HomeOrder(grid = listOf(folder(4, "ab")) + apps("cd")).combine(key("d"), key("c"), "")
        assertEquals(listOf("folder:4", "folder:5"), two.grid.map { it.key })
    }

    @Test fun takingOutOfAFolder() {
        val three = HomeOrder(grid = listOf(folder(1, "abc")) + apps("d"))
        assertEquals("[ac]bd", three.takeOut(1, id("b")).grid.text())
        assertEquals("[ac]db", three.takeOut(1, id("b"), Spot(Area.Grid, 2)).grid.text())
        val two = HomeOrder(grid = listOf(folder(1, "ab")))
        assertEquals("AppItem", two.takeOut(1, id("a")).grid[0]::class.simpleName)
        assertEquals("ba", two.takeOut(1, id("a")).grid.text())
    }

    @Test fun takingOutInAFullDockGoesToTheGrid() {
        val full = HomeOrder(apps("vwxy") + folder(1, "abc"), apps("d"))
        val out = full.takeOut(1, id("a"))
        assertEquals("vwxy[bc]", out.dock.text())
        assertEquals("ad", out.grid.text())
    }

    @Test fun reordersInsideAFolder() {
        val three = HomeOrder(grid = listOf(folder(1, "abc")))
        assertEquals("[bca]", three.moveInFolder(1, id("a"), 2).grid.text())
        assertSame(three, three.moveInFolder(1, id("z"), 0))
    }

    @Test fun removingAFolderKeepsItsApps() {
        assertEquals("xaby", HomeOrder(grid = apps("x") + folder(1, "ab") + apps("y")).removeFolder(1).grid.text())
        val full = HomeOrder(apps("vwxy") + folder(1, "abc"), apps("d")).removeFolder(1)
        assertEquals("vwxya", full.dock.text())
        assertEquals("bcd", full.grid.text())
    }

    @Test fun folderNamesAreCleaned() {
        assertEquals("a b", cleanFolderName("  a\nb\u0000 "))
        assertEquals(FOLDER_NAME_LIMIT, cleanFolderName("x".repeat(100)).length)
        val emoji = "x".repeat(FOLDER_NAME_LIMIT - 1) + "\uD83D\uDE00"
        assertEquals("x".repeat(FOLDER_NAME_LIMIT - 1), cleanFolderName(emoji))
    }

    @Test fun normalizedRepairsAnything() {
        val broken = HomeOrder(apps("abcdef"), apps("ag") + folder(1, "h") + folder(2, "") + folder(3, "ijg") + folder(3, "kl"))
        val fixed = broken.normalized()
        assertEquals("abcde", fixed.dock.text())
        assertEquals("fgh[ij][kl]", fixed.grid.text())
        assertEquals(fixed.items.size, fixed.items.map { it.key }.toSet().size)
    }
}
