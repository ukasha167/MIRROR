package dev.mirror.companion.home

import android.app.WallpaperColors
import android.app.WallpaperManager
import android.content.ComponentCallbacks2
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Color
import android.hardware.display.DisplayManager
import android.os.Bundle
import android.util.Log
import android.view.Display
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.lifecycleScope
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.io.IOException

/**
 * Mirror's home screen, for the display Mirror makes on the phone while the phone stays
 * locked. Android hides its own launcher there.
 *
 * Only the system and `adb shell` can start it: the manifest asks the caller for
 * WRITE_SECURE_SETTINGS. It never stays on the phone's own display, where it would cover the
 * lock screen: it closes itself there, and when its display goes away. If an app covers it at that
 * time, Android tells it nothing, and the next Home closes it.
 */
class HomeActivity : ComponentActivity() {
    private val apps by lazy { PhoneApps(applicationContext) }
    private val icons by lazy { IconLoader(apps) }
    private val store by lazy { OrderStore(File(filesDir, "home-order")) }
    private val state = HomeState(::save)
    private var homePresses by mutableIntStateOf(0)
    private var wallpaperText by mutableStateOf(WallpaperText.of(lightWallpaper = false))
    private var stopWatching: (() -> Unit)? = null
    private var loading: Job? = null
    private var drawer: DrawerMotion? = null
    private var isSeen = false
    private var ownDisplay = Display.INVALID_DISPLAY

    private val displays = object : DisplayManager.DisplayListener {
        override fun onDisplayAdded(id: Int) = Unit
        override fun onDisplayChanged(id: Int) = Unit
        override fun onDisplayRemoved(id: Int) {
            if (id == ownDisplay) finishAndRemoveTask()
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (leavePhoneDisplay()) return
        closeStaleHomes(this)
        val places = Places()
        val ui = HomeUi(state, places, icons, HomeActions(state, places, apps, window.decorView))
        drawer = ui.drawer
        setContent {
            HomeTheme {
                CompositionLocalProvider(LocalWallpaperText provides wallpaperText) { HomeScreen(ui, homePresses) }
            }
        }
    }

    /** Everything Home listens to starts here and ends in [onStop], so a hidden Home costs nothing. */
    override fun onStart() {
        super.onStart()
        if (leavePhoneDisplay()) return
        isSeen = true
        ownDisplay = display?.displayId ?: Display.INVALID_DISPLAY
        getSystemService(DisplayManager::class.java).registerDisplayListener(displays, null)
        stopWatching = apps.watch {
            icons.reload()
            load(after = 200)
        }
        icons.hold()
        readWallpaper()
        load()
    }

    override fun onStop() {
        super.onStop()
        isSeen = false
        getSystemService(DisplayManager::class.java).unregisterDisplayListener(displays)
        stopWatching?.invoke()
        stopWatching = null
        loading?.cancel()
        state.closeAll()
        lifecycleScope.launch { drawer?.closeNow() }
    }

    /**
     * The user asked for Home. From an app it comes back as it was, on the same page. On Home itself the first
     * press closes what is open, and the next one goes to the first page.
     */
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        val wasClear = !state.covered
        state.closeAll()
        if (isSeen && wasClear) homePresses++
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        leavePhoneDisplay()
    }

    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        if (level >= ComponentCallbacks2.TRIM_MEMORY_BACKGROUND) icons.release()
    }

    /** True when Home is on the phone's own display and has closed itself. */
    private fun leavePhoneDisplay(): Boolean {
        val id = display?.displayId ?: Display.DEFAULT_DISPLAY
        if (id != Display.DEFAULT_DISPLAY) return false
        if (!isFinishing) {
            Log.i(TAG, "Mirror Home does not open on the phone's own display")
            finishAndRemoveTask()
        }
        return true
    }

    private fun load(after: Long = 0) {
        loading?.cancel()
        loading = lifecycleScope.launch {
            // An app update sends several changes in a row.
            delay(after)
            val context = applicationContext
            val first = state.apps.isEmpty()
            val now = state.order
            val (installed, saved, order) = withContext(Dispatchers.IO) {
                val installed = apps.installed()
                val saved = if (first) store.load() else now
                val order = saved?.reconcile(installed)
                    ?: firstOrder(installed, SystemAppUsage(context).packagesByUse(), usualPackages(context))
                Triple(installed, saved, order)
            }
            if (installed.apps.isEmpty()) return@launch
            // The user moved something while the list was read. Their change comes first.
            val arranged = if (state.order == now) order else state.order.reconcile(installed)
            state.show(installed, arranged, saved)
        }
    }

    private fun readWallpaper() {
        val hints = WallpaperManager.getInstance(this).getWallpaperColors(WallpaperManager.FLAG_SYSTEM)?.colorHints ?: 0
        val light = hints and WallpaperColors.HINT_SUPPORTS_DARK_TEXT != 0
        wallpaperText = WallpaperText.of(light)
        val bars = if (light) SystemBarStyle.light(Color.TRANSPARENT, Color.TRANSPARENT) else SystemBarStyle.dark(Color.TRANSPARENT)
        enableEdgeToEdge(bars, bars)
    }

    /** Not tied to the screen, so an order changed just before Home closes is still written. */
    private fun save(order: HomeOrder) {
        saver.launch {
            try {
                store.save(order)
            } catch (e: IOException) {
                Log.w(TAG, "The order of the icons was not saved", e)
            }
        }
    }

    private companion object {
        const val TAG = "MirrorHome"

        /** One at a time, in the order of the changes. */
        @OptIn(ExperimentalCoroutinesApi::class)
        val saver = CoroutineScope(Dispatchers.IO.limitedParallelism(1))
    }
}
