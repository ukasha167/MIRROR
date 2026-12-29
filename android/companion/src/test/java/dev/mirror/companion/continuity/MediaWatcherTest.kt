package dev.mirror.companion.continuity

import dev.mirror.companion.continuity.MediaWatcher.Candidate
import android.media.session.PlaybackState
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
    fun aSeekStaysInTheSongAndNeedsAPlayerThatCan() {
        val can = PlaybackState.ACTION_SEEK_TO or PlaybackState.ACTION_PLAY
        assertEquals(61_500L, MediaWatcher.seekPlace(61_500L, 200_000L, can))
        assertEquals(200_000L, MediaWatcher.seekPlace(Long.MAX_VALUE, 200_000L, can))
        assertEquals(null, MediaWatcher.seekPlace(61_500L, 200_000L, PlaybackState.ACTION_PLAY))
        assertEquals(null, MediaWatcher.seekPlace(61_500L, 0L, can))
    }

    @Test
    fun whatPlaysComesFirstAndAPausedSongStays() {
        assertEquals(1, pick(Candidate(false, true, true), Candidate(true, true, false)))
        assertEquals(1, pick(Candidate(false, true, false), Candidate(false, true, true)))
        assertEquals(1, pick(Candidate(true, true, false), Candidate(true, true, true)))
    }
}
