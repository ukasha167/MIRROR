package dev.mirror.companion.app

import androidx.activity.compose.BackHandler
import androidx.annotation.DrawableRes
import androidx.annotation.StringRes
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.adaptive.navigationsuite.NavigationSuiteScaffold
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import dev.mirror.companion.R

enum class Place(@param:StringRes val title: Int, @param:DrawableRes val icon: Int) {
    HOME(R.string.home, R.drawable.ic_home),
    FILES(R.string.files, R.drawable.ic_folder),
    NOTIFICATIONS(R.string.notifications, R.drawable.ic_bell),
    SECURITY(R.string.security, R.drawable.ic_shield),
}

private const val LARGEST_NAME = 1.15f

/** Four names share the width of the phone, so they grow less than other text. */
@Composable
private fun PlaceName(place: Place) {
    val density = LocalDensity.current
    CompositionLocalProvider(LocalDensity provides Density(density.density, density.fontScale.coerceAtMost(LARGEST_NAME))) {
        Text(stringResource(place.title), maxLines = 1)
    }
}

/** A bar at the bottom of a phone, a rail at the side of a foldable or tablet. */
@Composable
fun MirrorApp(place: Place, go: (Place) -> Unit, page: @Composable (Place, isWide: Boolean) -> Unit) {
    BackHandler(place != Place.HOME) { go(Place.HOME) }
    NavigationSuiteScaffold(navigationSuiteItems = {
        Place.entries.forEach { each ->
            item(each == place, { go(each) }, { Icon(painterResource(each.icon), null) }, label = { PlaceName(each) })
        }
    }) {
        BoxWithConstraints {
            val isWide = maxWidth >= 720.dp
            val motion = MaterialTheme.motionScheme
            AnimatedContent(place, transitionSpec = { fadeIn(motion.defaultEffectsSpec()) togetherWith fadeOut(motion.fastEffectsSpec()) }, label = "page") {
                page(it, isWide)
            }
        }
    }
}
