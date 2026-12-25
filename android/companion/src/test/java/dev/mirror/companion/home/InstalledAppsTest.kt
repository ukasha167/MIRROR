package dev.mirror.companion.home

import org.junit.Assert.assertEquals
import org.junit.Test

class InstalledAppsTest {
    private fun info(name: String, profile: Long = 0, main: String = ".Main") =
        AppInfo(AppId("com.$name/$main", profile), name)

    private fun installed(names: String) = InstalledApps(names.map { info(it.toString()) })

    @Test fun theFirstHomeIsOnlyADock() {
        val order = firstOrder(installed("abcd"), null, usual = listOf("com.c", "com.gone", "com.a", "com.c"))
        assertEquals("ca", order.dock.text())
        assertEquals("", order.grid.text())
        val used = firstOrder(installed("abcdefgh"), listOf("com.h", "com.gone", "com.b", "com.c", "com.e", "com.d", "com.g"))
        assertEquals("hbced", used.dock.text())
        assertEquals("", used.grid.text())
    }

    @Test fun theDockGetsThePersonalCopyOfAnApp() {
        val both = InstalledApps(listOf(info("a", profile = 10), info("a")))
        assertEquals(0L, firstOrder(both, listOf("com.a")).dock[0].apps[0].profile)
    }

    @Test fun removedAppsLeaveAndTheRestStays() {
        val order = HomeOrder(apps("xy"), apps("a") + folder(1, "bc") + folder(2, "def") + apps("g"))
        val now = order.reconcile(installed("ybdfg"))
        assertEquals("y", now.dock.text())
        assertEquals("b[df]g", now.grid.text())
    }

    @Test fun newAppsAreOnlyInTheList() {
        assertEquals("c", HomeOrder(grid = apps("c")).reconcile(installed("zca")).grid.text())
    }

    @Test fun anUpdateThatRenamesTheStartScreenKeepsThePlace() {
        val now = HomeOrder(grid = apps("abc")).reconcile(
            InstalledApps(listOf(info("a"), info("b", main = ".NewMain"), info("c"))),
        )
        assertEquals("abc", now.grid.text())
        assertEquals("com.b/.NewMain", now.grid[1].apps[0].component)
    }

    @Test fun aSecondStartScreenDoesNotReplaceTheFirst() {
        val two = InstalledApps(listOf(info("a"), info("a", main = ".Second")))
        assertEquals(apps("a"), HomeOrder(grid = apps("a")).reconcile(two).grid)
    }

    @Test fun appsOfAProfileThatCannotBeReadStay() {
        val order = HomeOrder(grid = listOf(app("a"), app("w", 10)))
        assertEquals("aw", order.reconcile(InstalledApps(listOf(info("a")), setOf(10))).grid.text())
        assertEquals("a", order.reconcile(InstalledApps(listOf(info("a")))).grid.text())
    }
}
