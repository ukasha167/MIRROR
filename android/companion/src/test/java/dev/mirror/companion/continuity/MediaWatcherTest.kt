package dev.mirror.companion.continuity

import dev.mirror.companion.continuity.MediaWatcher.Candidate
import org.junit.Assert.assertEquals
import org.junit.Test

class MediaWatcherTest {
    private fun pick(vararg all: Candidate) = MediaWatcher.pick(all.toList())

    @Test
    fun aSessionWithoutASongWaits() {
        assertEquals(-1, pick())
        assertEquals(-1, pick(Candidate(isPlaying = true, hasSong = false, isShown = false)))
        assertEquals(1, pick(Candidate(true, false, false), Candidate(false, true, false)))
    }

    @Test
    fun whatPlaysComesFirstAndAPausedSongStays() {
        assertEquals(1, pick(Candidate(false, true, true), Candidate(true, true, false)))
        assertEquals(1, pick(Candidate(false, true, false), Candidate(false, true, true)))
        assertEquals(1, pick(Candidate(true, true, false), Candidate(true, true, true)))
    }
}
