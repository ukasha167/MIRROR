package dev.mirror.companion.continuity

import org.junit.Assert.assertEquals
import org.junit.Test

class NoticeMetricsTest {
    private fun clock(isTimer: Boolean = true, zeroAt: Long? = null, pausedMs: Long? = null) = ClockReading("Tea", isTimer, zeroAt, pausedMs)

    @Test
    fun theMacCountsDownToTheEndOfATimerThatRuns() {
        assertEquals(1_000_000L, NoticeMetrics.end(clock(zeroAt = 1_000_000)))
        assertEquals(0L, NoticeMetrics.end(clock(zeroAt = -5)))
        assertEquals(0L, NoticeMetrics.end(clock(isTimer = false, zeroAt = 1_000_000)))
        assertEquals(0L, NoticeMetrics.end(clock(pausedMs = 60_000)))
        assertEquals(0L, NoticeMetrics.end(null))
    }

    @Test
    fun aPausedClockShowsItsTime() {
        assertEquals("4:05", NoticeMetrics.paused(clock(pausedMs = 245_000)))
        assertEquals("1:00:09", NoticeMetrics.paused(clock(isTimer = false, pausedMs = 3_609_000)))
        assertEquals("0:03", NoticeMetrics.paused(clock(pausedMs = -3_000)))
        assertEquals("", NoticeMetrics.paused(clock(zeroAt = 1_000_000)))
        assertEquals("", NoticeMetrics.paused(null))
    }
}
