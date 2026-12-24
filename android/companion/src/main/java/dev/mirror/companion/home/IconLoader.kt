package dev.mirror.companion.home

import androidx.compose.runtime.Composable
import androidx.compose.runtime.State
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.withContext

/**
 * Loads icons for the icons on screen. Nothing is cached here: an image lives as long as the
 * icon that shows it, so a page that goes away takes its images with it.
 */
class IconLoader(private val apps: PhoneApps) {
    @OptIn(ExperimentalCoroutinesApi::class)
    private val worker: CoroutineDispatcher = Dispatchers.IO.limitedParallelism(2)

    /** Goes up when an app changed, so its icon may have too. */
    private var version by mutableIntStateOf(0)
    private var held by mutableStateOf(true)

    fun reload() {
        version++
    }

    /** Drops every image, for when Android wants the memory while Home is out of sight. */
    fun release() {
        held = false
    }

    fun hold() {
        held = true
    }

    /** Null until the image is there. An icon that reloads keeps the old image until then. */
    @Composable
    fun load(app: AppId, size: Int): State<ImageBitmap?> =
        produceState<ImageBitmap?>(null, app, size, version, held) {
            value = if (held && size > 0) withContext(worker) { apps.icon(app, size)?.asImageBitmap() } else null
        }
}
