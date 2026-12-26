package dev.mirror.companion.share

import org.junit.Assert.assertEquals
import org.junit.Test

class ProgressNoticeTest {
    @Test fun aPartStaysInsideTheBar() {
        assertEquals(0, ProgressNotice.permille(-5, 10))
        assertEquals(500, ProgressNotice.permille(5, 10))
        assertEquals(1000, ProgressNotice.permille(11, 10))
        assertEquals(500, ProgressNotice.permille(Long.MAX_VALUE / 2, Long.MAX_VALUE))
    }
}
