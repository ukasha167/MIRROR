package dev.mirror.companion.home

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.dynamicDarkColorScheme
import androidx.compose.material3.dynamicLightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Stable
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext

/** What every part of Home needs. One for each activity. */
@Stable
class HomeUi(val state: HomeState, val places: Places, val icons: IconLoader, val actions: HomeActions) {
    val keys = HomeKeys(state, actions)
    val drawer = DrawerMotion(state)

    /** Gives the keyboard to the icons. */
    val focus = FocusRequester()
}

/** Text that sits on the wallpaper itself. Android says whether the wallpaper is light enough for dark text. */
data class WallpaperText(val color: Color, val shadow: Shadow?) {
    companion object {
        fun of(lightWallpaper: Boolean) =
            if (lightWallpaper) WallpaperText(Color(0xFF1A1A1A), null)
            else WallpaperText(Color.White, Shadow(Color.Black.copy(alpha = 0.6f), Offset(0f, 1f), 6f))
    }
}

/** The user's own colours, which Android makes from the wallpaper. */
@Composable
fun HomeTheme(content: @Composable () -> Unit) {
    val context = LocalContext.current
    val dark = isSystemInDarkTheme()
    val configuration = LocalConfiguration.current
    val colors = remember(dark, configuration) {
        if (dark) dynamicDarkColorScheme(context) else dynamicLightColorScheme(context)
    }
    MaterialTheme(colorScheme = colors, content = content)
}

val LocalWallpaperText = staticCompositionLocalOf { WallpaperText.of(lightWallpaper = false) }
