package dev.mirror.companion.home

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class HomeTasksTest {
    @Test
    fun addressNamesTheDisplay() {
        assertEquals(57, displayOf("mirror-home:57"))
        for (other in listOf(null, "", "57", "mirror-home:", "mirror-home:x", "https:57", "mirror-home:99999999999")) {
            assertNull(other, displayOf(other))
        }
    }
}
