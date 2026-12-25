package dev.mirror.companion.home

import androidx.compose.ui.geometry.Offset
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class HomeStateTest {
    private val saved = mutableListOf<HomeOrder>()
    private val state = HomeState(saved::add)

    private fun show(order: HomeOrder) {
        val apps = order.items.flatMap { it.apps }.map { AppInfo(it, it.packageName.removePrefix("com.")) }
        state.show(InstalledApps(apps), order, order)
    }

    @Test fun aDragIsSavedOnceWhenItIsDropped() {
        show(HomeOrder(grid = apps("abc")))
        state.startDrag(app("a"), Offset.Zero)
        state.dragOver(DropTarget.Insert(Spot(Area.Grid, 1)))
        state.dragOver(DropTarget.Insert(Spot(Area.Grid, 2)))
        assertEquals("bca", state.shown.grid.text())
        assertEquals("abc", state.order.grid.text())
        assertTrue(saved.isEmpty())
        state.drop()
        assertEquals("bca", saved.single().grid.text())
        assertEquals(app("a").key, state.landing?.targetKey)
    }

    @Test fun escapeDuringADragPutsEverythingBack() {
        show(HomeOrder(grid = listOf(folder(1, "abc")) + apps("d")))
        state.openFolder(1)
        state.startDrag(app("a"), Offset.Zero)
        state.dragOutOfFolder()
        state.dragOver(DropTarget.Insert(Spot(Area.Grid, 2)))
        assertEquals("[bc]da", state.shown.grid.text())
        assertTrue(state.closeOne())
        assertEquals("[abc]d", state.shown.grid.text())
        assertTrue(saved.isEmpty())
    }

    @Test fun droppingOnAnAppLandsInTheNewFolder() {
        show(HomeOrder(grid = apps("abc")))
        state.startDrag(app("c"), Offset.Zero)
        state.dragOver(DropTarget.Onto(app("a").key))
        state.drop()
        assertEquals("[ac]b", state.order.grid.text())
        assertEquals("folder:1", state.landing?.targetKey)
    }

    @Test fun reordersInTheOpenFolder() {
        show(HomeOrder(grid = listOf(folder(1, "abc"))))
        state.openFolder(1)
        state.startDrag(app("a"), Offset.Zero)
        state.dragInFolder(2)
        state.drop()
        assertEquals("[bca]", state.order.grid.text())
        assertEquals(app("a").key, state.landing?.targetKey)
    }

    @Test fun nothingIsSavedWhenNothingChanged() {
        show(HomeOrder(grid = apps("abc")))
        state.startDrag(app("a"), Offset.Zero)
        state.drop()
        state.change { it.nudge(app("a").key, -1) }
        assertTrue(saved.isEmpty())
    }

    @Test fun layersCloseFromTheTop() {
        show(HomeOrder(grid = listOf(folder(1, "ab"))))
        state.openFolder(1)
        state.openMenu(app("a"), "in/x")
        assertTrue(state.closeOne())
        assertNull(state.menu)
        assertEquals(1, state.folder?.id)
        assertTrue(state.closeOne())
        assertFalse(state.closeOne())
    }

    @Test fun theOpenFolderClosesWhenItsAppsAreRemoved() {
        show(HomeOrder(grid = listOf(folder(1, "ab"))))
        state.openFolder(1)
        show(HomeOrder(grid = apps("a")))
        assertNull(state.folder)
        assertFalse(state.covered)
    }

    @Test fun theSearchKeepsItsPlaceInTheList() {
        show(HomeOrder(grid = listOf(app("one"), app("only"), app("two"))))
        state.search("o")
        assertEquals(listOf("one", "only", "two"), state.results.map { it.label })
        state.selectResult(5)
        assertEquals(2, state.result)
        state.search("on")
        assertEquals(0, state.result)
    }

    @Test fun theListShowsEveryAppByName() {
        show(HomeOrder(dock = apps("c"), grid = apps("ba")))
        state.openList()
        assertEquals(listOf("a", "b", "c"), state.results.map { it.label })
        // Enter opens nothing before an app is chosen.
        assertEquals(-1, state.result)
        assertFalse(state.typing)
        state.selectResult(4)
        assertEquals(0, state.result)
        assertTrue(state.closeOne())
        assertNull(state.query)
    }

    @Test fun anAppIsDraggedFromTheListToHome() {
        show(HomeOrder(grid = apps("ab")))
        state.openList()
        state.startDrag(app("n"), Offset.Zero)
        assertNull(state.query)
        assertEquals("abn", state.shown.grid.text())
        state.dragOver(DropTarget.Insert(Spot(Area.Grid, 0)))
        state.drop()
        assertEquals("nab", saved.single().grid.text())
        state.openList()
        state.startDrag(app("m"), Offset.Zero)
        state.cancelDrag()
        assertEquals("nab", state.shown.grid.text())
    }

    @Test fun theListOpensAndClosesByWayOrBySpeed() {
        assertFalse(DrawerMotion.opens(wasOpen = false, shown = 0.1f, speed = 0f))
        assertTrue(DrawerMotion.opens(wasOpen = false, shown = 0.3f, speed = 0f))
        assertTrue(DrawerMotion.opens(wasOpen = false, shown = 0.05f, speed = 1f))
        assertFalse(DrawerMotion.opens(wasOpen = false, shown = 0.5f, speed = -1f))
        assertTrue(DrawerMotion.opens(wasOpen = true, shown = 0.9f, speed = 0f))
        assertFalse(DrawerMotion.opens(wasOpen = true, shown = 0.7f, speed = 0f))
    }

    @Test fun springsFollowResponseAndDamping() {
        assertEquals(194.96f, Motion.stiffness(0.45), 0.1f)
        assertEquals(438.65f, Motion.stiffness(0.3), 0.1f)
    }
}
