package dev.mirror.companion.app

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialShapes
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.toPath
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Matrix
import androidx.compose.ui.graphics.Outline
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathOperation
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.graphics.shapes.Morph
import dev.mirror.companion.R
import dev.mirror.companion.mac.MacState
import dev.mirror.companion.mac.Reach

/**
 * The Mac, seen from the front: a screen that stands on its base. The further away it is, the more of the base goes
 * into the screen, until a plain card is left.
 */
internal class LaptopShape(private val open: Float) : Shape {
    override fun createOutline(size: Size, layoutDirection: LayoutDirection, density: Density): Outline = with(density) {
        val open = open.coerceIn(0f, 1.15f)
        val base = 18.dp.toPx() * open
        val inset = 22.dp.toPx() * open
        val round = CornerRadius((44.dp.toPx() - 16.dp.toPx() * open))
        val foot = CornerRadius(base.coerceAtLeast(0f))
        val lid = Path().apply {
            addRoundRect(RoundRect(Rect(inset, 0f, size.width - inset, size.height - base), round, round,
                CornerRadius(round.x * (1 - open).coerceAtLeast(0f)), CornerRadius(round.x * (1 - open).coerceAtLeast(0f))))
        }
        if (base < 1f) return Outline.Generic(lid)
        val stand = Path().apply {
            val top = CornerRadius(4.dp.toPx() * open)
            addRoundRect(RoundRect(Rect(0f, size.height - base, size.width, size.height), top, top, foot, foot))
        }
        Outline.Generic(Path.combine(PathOperation.Union, lid, stand))
    }
}

private val Reach.openness get() = when (this) {
    Reach.CONNECTED -> 1f
    Reach.NEARBY -> 0.5f
    Reach.AWAY -> 0f
}

@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun MacCard(mac: MacState, detail: String, modifier: Modifier = Modifier) {
    val colors = MaterialTheme.colorScheme
    val motion = MaterialTheme.motionScheme
    val (back, front) = when (mac.reach) {
        Reach.CONNECTED -> colors.primaryContainer to colors.onPrimaryContainer
        Reach.NEARBY -> colors.secondaryContainer to colors.onSecondaryContainer
        Reach.AWAY -> colors.surfaceContainerHighest to colors.onSurface
    }
    val open by animateFloatAsState(mac.reach.openness, motion.slowSpatialSpec(), label = "open")
    val fill by animateColorAsState(back, motion.slowEffectsSpec(), label = "fill")
    val ink by animateColorAsState(front, motion.slowEffectsSpec(), label = "ink")
    Box(modifier.fillMaxWidth().heightIn(min = 280.dp).clip(LaptopShape(open)).background(fill)) {
        Column(Modifier.align(Alignment.CenterStart).fillMaxWidth().padding(horizontal = 48.dp, vertical = 44.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp)) {
            ReachBadge(mac.reach, ink, fill)
            Text(mac.name ?: stringResource(R.string.the_mac), style = MaterialTheme.typography.titleLarge, color = ink)
            Text(stringResource(mac.reach.title), Modifier.semantics { heading() },
                style = MaterialTheme.typography.displayMediumEmphasized, color = ink)
            Text(detail, style = MaterialTheme.typography.bodyLarge, color = ink)
        }
    }
}

val Reach.title get() = when (this) {
    Reach.CONNECTED -> R.string.state_connected
    Reach.NEARBY -> R.string.state_nearby
    Reach.AWAY -> R.string.state_away
}

/** A sun for "Connected", a cookie for "Nearby" and a circle for "Not nearby", each growing out of the one before. */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun ReachBadge(reach: Reach, back: Color, front: Color) {
    val far = remember { Morph(MaterialShapes.Circle, MaterialShapes.Cookie7Sided) }
    val near = remember { Morph(MaterialShapes.Cookie7Sided, MaterialShapes.Sunny) }
    val place by animateFloatAsState(reach.ordinal.toFloat(), MaterialTheme.motionScheme.slowSpatialSpec(), label = "badge")
    Box(Modifier.size(64.dp), Alignment.Center) {
        Canvas(Modifier.matchParentSize()) {
            val path = if (place < 1f) far.toPath(place.coerceIn(0f, 1f)) else near.toPath((place - 1f).coerceIn(0f, 1f))
            // The library's shapes have a side of 1.
            path.transform(Matrix().apply { scale(size.width, size.height) })
            val bounds = path.getBounds()
            translate((size.width - bounds.width) / 2 - bounds.left, (size.height - bounds.height) / 2 - bounds.top) { drawPath(path, back) }
        }
        Icon(painterResource(R.drawable.ic_laptop), null, Modifier.size(28.dp), tint = front)
    }
}
