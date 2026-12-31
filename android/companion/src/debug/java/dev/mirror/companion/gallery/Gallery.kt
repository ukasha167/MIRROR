package dev.mirror.companion.gallery

import android.app.Presentation
import android.content.Context
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.PixelFormat
import android.hardware.display.DisplayManager
import android.media.ImageReader
import android.os.Handler
import android.os.LocaleList
import android.os.Looper
import android.view.ContextThemeWrapper
import android.view.WindowManager
import androidx.activity.OnBackPressedDispatcher
import androidx.activity.OnBackPressedDispatcherOwner
import androidx.activity.compose.LocalOnBackPressedDispatcherOwner
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Composable
import androidx.compose.ui.platform.ComposeView
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleRegistry
import androidx.lifecycle.setViewTreeLifecycleOwner
import androidx.savedstate.SavedStateRegistryController
import androidx.savedstate.SavedStateRegistryOwner
import androidx.savedstate.setViewTreeSavedStateRegistryOwner
import dev.mirror.companion.R
import dev.mirror.companion.app.MirrorTheme
import java.io.File
import java.util.Locale
import java.util.concurrent.CountDownLatch

/** Draws the screens on a display of its own, which nobody sees, and saves each as a PNG. */
class Gallery(private val context: Context) {
    private class Look(val name: String, val width: Int = 411, val height: Int = 891, val dark: Boolean = false, val text: Float = 1f, val language: String = "en")

    private val looks = listOf(
        Look("light"), Look("dark", dark = true), Look("large", text = 2f), Look("urdu", language = "ur"),
        Look("foldable", 840, 900), Look("tablet", 1280, 800, dark = true),
    )
    private val folder = File(context.getExternalFilesDir(null), "gallery").apply { deleteRecursively(); mkdirs() }
    private val main = Handler(Looper.getMainLooper())

    /** Not on the main thread. */
    fun draw(only: String?): Int {
        var count = 0
        for (look in looks.filter { only == null || it.name == only }) for ((name, screen) in Samples.screens) {
            picture(look, screen).compress(Bitmap.CompressFormat.PNG, 100, File(folder, "${look.name}-$name.png").outputStream())
            count++
        }
        return count
    }

    private fun picture(look: Look, screen: @Composable () -> Unit): Bitmap {
        val (width, height) = look.width * SCALE to look.height * SCALE
        val reader = ImageReader.newInstance(width, height, PixelFormat.RGBA_8888, 3)
        val display = context.getSystemService(DisplayManager::class.java).createVirtualDisplay("gallery", width, height, 160 * SCALE,
            reader.surface, DisplayManager.VIRTUAL_DISPLAY_FLAG_PRESENTATION or DisplayManager.VIRTUAL_DISPLAY_FLAG_OWN_CONTENT_ONLY)
        var shown: Presentation? = null
        try {
            // Android formats times in the language of the process.
            Locale.setDefault(Locale.forLanguageTag(look.language))
            onMain { shown = Presentation(context, display.display, R.style.Theme_Mirror).also { show(it, look, screen) } }
            // The springs come to rest, and the fonts are there. Right after the installation the first picture takes longer.
            Thread.sleep(REST_MS)
            var image = reader.acquireLatestImage()
            for (i in 1..FIRST_TRIES) if (image == null) {
                Thread.sleep(REST_MS)
                image = reader.acquireLatestImage()
            }
            checkNotNull(image) { "Android drew nothing for ${look.name}." }
            image.use {
                val plane = it.planes[0]
                val row = plane.rowStride / plane.pixelStride
                val wide = Bitmap.createBitmap(row, height, Bitmap.Config.ARGB_8888).apply { copyPixelsFromBuffer(plane.buffer) }
                return Bitmap.createBitmap(wide, 0, 0, width, height)
            }
        } finally {
            onMain { shown?.dismiss() }
            display.release()
            reader.close()
        }
    }

    private fun show(window: Presentation, look: Look, screen: @Composable () -> Unit) {
        val wanted = Configuration(window.context.resources.configuration).apply {
            uiMode = (uiMode and Configuration.UI_MODE_NIGHT_MASK.inv()) or if (look.dark) Configuration.UI_MODE_NIGHT_YES else Configuration.UI_MODE_NIGHT_NO
            fontScale = look.text
            setLocales(LocaleList.forLanguageTags(look.language))
            densityDpi = 160 * SCALE
            screenWidthDp = look.width
            screenHeightDp = look.height
        }
        val dressed = ContextThemeWrapper(window.context, R.style.Theme_Mirror).apply { applyOverrideConfiguration(wanted) }
        val owner = Owner()
        val view = ComposeView(dressed)
        view.setViewTreeLifecycleOwner(owner)
        view.setViewTreeSavedStateRegistryOwner(owner)
        view.setContent {
            CompositionLocalProvider(
                LocalContext provides dressed, LocalConfiguration provides wanted, LocalDensity provides Density(SCALE.toFloat(), look.text),
                LocalLayoutDirection provides if (look.language == "ur") LayoutDirection.Rtl else LayoutDirection.Ltr,
                LocalOnBackPressedDispatcherOwner provides owner,
            ) { MirrorTheme(look.dark) { screen() } }
        }
        window.setContentView(view)
        window.window?.setLayout(WindowManager.LayoutParams.MATCH_PARENT, WindowManager.LayoutParams.MATCH_PARENT)
        window.show()
    }

    /** What an activity gives to Compose. */
    private class Owner : SavedStateRegistryOwner, OnBackPressedDispatcherOwner {
        private val saved = SavedStateRegistryController.create(this)
        override val lifecycle = LifecycleRegistry(this)
        override val savedStateRegistry get() = saved.savedStateRegistry
        override val onBackPressedDispatcher = OnBackPressedDispatcher(null)

        init {
            saved.performRestore(null)
            lifecycle.currentState = Lifecycle.State.RESUMED
        }
    }

    private fun onMain(work: () -> Unit) {
        val done = CountDownLatch(1)
        var problem: Throwable? = null
        main.post {
            problem = runCatching(work).exceptionOrNull()
            done.countDown()
        }
        done.await()
        problem?.let { throw it }
    }

    private companion object {
        const val SCALE = 2
        const val REST_MS = 900L
        const val FIRST_TRIES = 6
    }
}
