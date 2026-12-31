package dev.mirror.companion.mac

import dev.mirror.companion.app.byDay
import java.time.LocalDate
import java.time.ZoneOffset
import org.junit.Assert.assertEquals
import org.junit.Test

class MacHistoryTest {
    private fun file(id: String, at: Long = 0, name: String = "a.jpg") = MovedFile(id, name, "image/jpeg", 5, true, false, at)

    @Test fun aNameMayHoldAnything() {
        val files = listOf(file("1", 7, "a\tb\nc %.jpg"), file("2", 8, "تصویر.png").copy(size = -1, toPhone = false, inDownload = true, address = "content://x/1?a=b"))
        assertEquals(files, MacLines.files(MacLines.write(files)))
    }

    @Test fun aDamagedLineCostsOnlyItself() {
        val good = MacLines.write(listOf(file("1")))
        assertEquals(listOf(file("1")), MacLines.files("nonsense\n$good\n1\ta\tb\tx\t1\t1\t1\t"))
        assertEquals(emptyList<MovedFile>(), MacLines.files(""))
        assertEquals(listOf(MacSession(1, 2)), MacLines.sessions("1\t2\nx\t3"))
    }

    @Test fun aFileThatMovesAgainIsInTheListOnce() {
        val files = MacHistory.add(MacHistory.add(listOf(file("1", 1)), file("2", 2)), file("1", 3))
        assertEquals(listOf("1" to 3L, "2" to 2L), files.map { it.id to it.at })
        assertEquals(MacHistory.MOST, MacHistory.add(List(MacHistory.MOST) { file("old $it") }, file("new")).size)
    }

    @Test fun twoWindowsAreOneSession() {
        var sessions = MacHistory.follow(emptyList(), 0, 5)
        assertEquals(emptyList<MacSession>(), sessions)
        sessions = MacHistory.follow(sessions, 1, 10)
        sessions = MacHistory.follow(sessions, 2, 20)
        sessions = MacHistory.follow(sessions, 1, 30)
        assertEquals(listOf(MacSession(10)), sessions)
        sessions = MacHistory.follow(MacHistory.follow(sessions, 0, 40), 0, 50)
        assertEquals(listOf(MacSession(10, 40)), sessions)
        // The clock went back.
        assertEquals(MacSession(60, 60), MacHistory.follow(MacHistory.follow(sessions, 1, 60), 0, 55)[0])
    }

    @Test fun eachDayHasItsFilesWithTheNewestFirst() {
        val day = 86_400_000L
        val days = byDay(listOf(file("1", 5), file("2", day + 1), file("3", day + 9)), ZoneOffset.UTC)
        assertEquals(listOf(LocalDate.of(1970, 1, 2) to listOf("3", "2"), LocalDate.of(1970, 1, 1) to listOf("1")), days.map { (d, f) -> d to f.map { it.id } })
    }

    @Test fun progressStaysInsideTheBar() {
        assertEquals(0f, Moving("a", true, 5, 0).part)
        assertEquals(0.5f, Moving("a", true, 5, 10).part)
        assertEquals(1f, Moving("a", true, 11, 10).part)
    }
}
