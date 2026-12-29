package dev.mirror.companion.announce

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test

class AnnouncementTest {
    private val log = mutableListOf<String>()
    private val announcement = Announcement(object : Announcement.Board {
        override fun show(port: Int) { log += "show $port" }
        override fun takeBack() { log += "take back" }
    })

    @Test
    fun `a helper that asks twice is announced once, and its end takes it back`() {
        val helper = Any()
        announcement.begin(helper, 47113)
        announcement.begin(helper, 47113)
        announcement.end(helper)
        announcement.end(helper)
        assertEquals(listOf("show 47113", "take back"), log)
    }

    @Test
    fun `the late end of an old helper leaves the new one announced`() {
        val old = Any()
        announcement.begin(old, 47113)
        announcement.begin(Any(), 40000)
        announcement.end(old)
        assertEquals(listOf("show 47113", "take back", "show 40000"), log)
    }

    @Test
    fun `a port that cannot be is refused, and one that Android refused is tried again`() {
        assertFalse(announcement.begin(Any(), 0))
        assertFalse(announcement.begin(Any(), 65536))
        announcement.begin(Any(), 47113)
        announcement.failed()
        announcement.begin(Any(), 47113)
        assertEquals(listOf("show 47113", "show 47113"), log)
    }
}
