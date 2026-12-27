package dev.mirror.companion.continuity

import android.content.ComponentName
import android.content.Context
import android.graphics.Bitmap
import android.media.MediaMetadata
import android.media.session.MediaController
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
    private var activeController: MediaController? = null

    private val sessionsListener = MediaSessionManager.OnActiveSessionsChangedListener { controllers ->
        bindController(pickController(controllers.orEmpty()))
    }

    private val mediaCallback = object : MediaController.Callback() {
        override fun onPlaybackStateChanged(state: PlaybackState?) = publish()
        override fun onMetadataChanged(metadata: MediaMetadata?) = publish()
        override fun onSessionDestroyed() {
            activeController = null
            onUpdate(ParsedMedia.INACTIVE)
        }
    }

    fun start() {
        val manager = context.getSystemService(MediaSessionManager::class.java) ?: return
        mediaManager = manager
        try {
            manager.addOnActiveSessionsChangedListener(sessionsListener, listenerComponent)
            bindController(pickController(manager.getActiveSessions(listenerComponent)))
        } catch (e: SecurityException) {
            Log.w(TAG, "Notification access not active for media sessions", e)
        }
    }

    fun stop() {
        try {
            mediaManager?.removeOnActiveSessionsChangedListener(sessionsListener)
        } catch (_: Exception) {}
        activeController?.unregisterCallback(mediaCallback)
        activeController = null
    }

    fun execute(action: MediaAction) {
        val controller = activeController ?: return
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

    fun publish() {
        val controller = activeController
        val meta = controller?.metadata
        if (controller == null || meta == null) {
            onUpdate(ParsedMedia.INACTIVE)
            return
        }
        val title = NotificationParser.cap(
            meta.getString(MediaMetadata.METADATA_KEY_DISPLAY_TITLE)
                ?: meta.getString(MediaMetadata.METADATA_KEY_TITLE),
            160
        )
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

    private fun pickController(controllers: List<MediaController>): MediaController? =
        controllers.firstOrNull { it.playbackState?.state == PlaybackState.STATE_PLAYING }
            ?: controllers.firstOrNull { it.metadata != null }

    private fun bindController(next: MediaController?) {
        if (activeController?.sessionToken == next?.sessionToken) {
            publish()
            return
        }
        activeController?.unregisterCallback(mediaCallback)
        activeController = next
        next?.registerCallback(mediaCallback)
        publish()
    }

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
    }
}
