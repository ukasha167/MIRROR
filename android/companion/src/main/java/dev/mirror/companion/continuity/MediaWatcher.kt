package dev.mirror.companion.continuity

import android.content.ComponentName
import android.content.Context
import android.graphics.Bitmap
import android.media.MediaMetadata
import android.media.session.MediaController
import android.media.session.MediaSession
import android.media.session.MediaSessionManager
import android.media.session.PlaybackState
import android.os.SystemClock
import android.util.Log
import dev.mirror.link.LinkMessages.MediaAction
import java.io.ByteArrayOutputStream

/** Watches active Android MediaSessions for Now Playing metadata and executes Mac media commands. */
internal class MediaWatcher(
    private val context: Context,
    private val listenerComponent: ComponentName,
    private val appLabel: (String) -> String,
    private val onUpdate: (ParsedMedia) -> Unit,
) {
    private var mediaManager: MediaSessionManager? = null
    /** All of them: a new session often has no song yet, and Android tells later changes to a listener of it only. */
    private val watched = LinkedHashMap<MediaSession.Token, Pair<MediaController, MediaController.Callback>>()
    private var shown: MediaSession.Token? = null

    private val sessionsListener = MediaSessionManager.OnActiveSessionsChangedListener { controllers ->
        watch(controllers.orEmpty())
    }

    private inner class Ear(private val token: MediaSession.Token) : MediaController.Callback() {
        override fun onPlaybackStateChanged(state: PlaybackState?) = publish()
        override fun onMetadataChanged(metadata: MediaMetadata?) = publish()
        override fun onSessionDestroyed() {
            forget(token)
            publish()
        }
    }

    fun start() {
        val manager = context.getSystemService(MediaSessionManager::class.java) ?: return
        mediaManager = manager
        try {
            manager.addOnActiveSessionsChangedListener(sessionsListener, listenerComponent)
            watch(manager.getActiveSessions(listenerComponent))
        } catch (e: SecurityException) {
            Log.w(TAG, "Notification access not active for media sessions", e)
        }
    }

    fun stop() {
        try {
            mediaManager?.removeOnActiveSessionsChangedListener(sessionsListener)
        } catch (_: Exception) {}
        watched.keys.toList().forEach(::forget)
    }

    fun execute(action: MediaAction) {
        val controller = current() ?: return
        val controls = controller.transportControls
        when (action) {
            MediaAction.PLAY -> controls.play()
            MediaAction.PAUSE -> controls.pause()
            MediaAction.TOGGLE -> {
                val state = controller.playbackState?.state
                if (state == PlaybackState.STATE_PLAYING || state == PlaybackState.STATE_BUFFERING) {
                    controls.pause()
                } else {
                    controls.play()
                }
            }
            MediaAction.NEXT -> controls.skipToNext()
            MediaAction.PREVIOUS -> controls.skipToPrevious()
        }
    }

    /** The Mac shows the new place already. Where the player cannot go there, it hears the true one. */
    fun seek(positionMs: Long) {
        val controller = current() ?: return
        val duration = controller.metadata?.getLong(MediaMetadata.METADATA_KEY_DURATION) ?: 0L
        val place = seekPlace(positionMs, duration, controller.playbackState?.actions ?: 0L)
        if (place == null) publish() else controller.transportControls.seekTo(place)
    }

    fun publish() {
        val controller = current()
        val meta = controller?.metadata
        if (controller == null || meta == null) {
            onUpdate(ParsedMedia.INACTIVE)
            return
        }
        val title = title(meta)
        if (title.isEmpty()) {
            onUpdate(ParsedMedia.INACTIVE)
            return
        }
        val artist = NotificationParser.cap(
            meta.getString(MediaMetadata.METADATA_KEY_ARTIST)
                ?: meta.getString(MediaMetadata.METADATA_KEY_ALBUM_ARTIST),
            120
        )
        val album = NotificationParser.cap(meta.getString(MediaMetadata.METADATA_KEY_ALBUM), 120)
        val playback = controller.playbackState
        val playing = playback?.state == PlaybackState.STATE_PLAYING || playback?.state == PlaybackState.STATE_BUFFERING
        val duration = meta.getLong(MediaMetadata.METADATA_KEY_DURATION).coerceAtLeast(0L)
        // Android tells where it was at the last change, not where it is.
        val since = if (playback?.state == PlaybackState.STATE_PLAYING && playback.lastPositionUpdateTime > 0) {
            ((SystemClock.elapsedRealtime() - playback.lastPositionUpdateTime) * playback.playbackSpeed).toLong()
        } else 0L
        val position = ((playback?.position ?: 0L) + since).coerceAtLeast(0L).let { if (duration > 0) it.coerceAtMost(duration) else it }
        val art = compressArt(
            meta.getBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART)
                ?: meta.getBitmap(MediaMetadata.METADATA_KEY_ART)
        )
        onUpdate(
            ParsedMedia(
                active = true,
                playing = playing,
                app = NotificationParser.cap(controller.packageName, 160),
                appLabel = NotificationParser.cap(appLabel(controller.packageName), 80),
                title = title,
                artist = artist,
                album = album,
                durationMs = duration,
                positionMs = position,
                artwork = art,
            )
        )
    }

    private fun title(meta: MediaMetadata?): String = NotificationParser.cap(
        meta?.getString(MediaMetadata.METADATA_KEY_DISPLAY_TITLE) ?: meta?.getString(MediaMetadata.METADATA_KEY_TITLE),
        160
    )

    private fun watch(controllers: List<MediaController>) {
        val now = controllers.map { it.sessionToken }.toSet()
        watched.keys.filter { it !in now }.forEach(::forget)
        for (controller in controllers) {
            val token = controller.sessionToken
            if (token in watched) continue
            val ear = Ear(token)
            watched[token] = controller to ear
            controller.registerCallback(ear)
        }
        publish()
    }

    private fun forget(token: MediaSession.Token) {
        val (controller, ear) = watched.remove(token) ?: return
        controller.unregisterCallback(ear)
        if (shown == token) shown = null
    }

    private fun current(): MediaController? {
        val controllers = watched.values.map { it.first }
        val index = pick(controllers.map {
            Candidate(it.playbackState?.state == PlaybackState.STATE_PLAYING, title(it.metadata).isNotEmpty(), it.sessionToken == shown)
        })
        val found = controllers.getOrNull(index)
        shown = found?.sessionToken
        return found
    }

    data class Candidate(val isPlaying: Boolean, val hasSong: Boolean, val isShown: Boolean)

    private fun compressArt(source: Bitmap?): ByteArray {
        source ?: return ByteArray(0)
        val scaled = Bitmap.createScaledBitmap(source, 256, 256, true)
        val out = ByteArrayOutputStream()
        scaled.compress(Bitmap.CompressFormat.JPEG, 78, out)
        if (scaled !== source) scaled.recycle()
        val bytes = out.toByteArray()
        return if (bytes.size <= NotificationParser.MAX_ARTWORK_BYTES) bytes else ByteArray(0)
    }

    companion object {
        private const val TAG = "MirrorMediaWatcher"

        /** Null: this player cannot be moved, as during an advertisement or a live programme. */
        fun seekPlace(wanted: Long, duration: Long, actions: Long): Long? =
            if (actions and PlaybackState.ACTION_SEEK_TO == 0L || duration <= 0L) null else wanted.coerceIn(0L, duration)

        /** The one that plays, then the one that the Mac shows already, then any with a song. -1: none. */
        fun pick(all: List<Candidate>): Int {
            val songs = all.withIndex().filter { it.value.hasSong }
            val best = songs.filter { it.value.isPlaying }.ifEmpty { songs }
            return (best.firstOrNull { it.value.isShown } ?: best.firstOrNull())?.index ?: -1
        }
    }
}
