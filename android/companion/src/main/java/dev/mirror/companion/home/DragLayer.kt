package dev.mirror.companion.home

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.VectorConverter
import androidx.compose.foundation.layout.absoluteOffset
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.round
import kotlinx.coroutines.launch

/** The icon under the pointer, above everything else. After a drop it springs to its place. */
@Composable
fun DragLayer(ui: HomeUi) {
    val state = ui.state
    val landing = state.landing
    val item = state.drag?.item ?: landing?.item ?: return
    val size = state.layout.iconSize.dp
    val half = with(LocalDensity.current) { size.toPx() / 2 }
    val scale = remember(item.key) { Animatable(1f) }
    // An icon that joins a folder shrinks into it.
    val target = if (landing == null) 1.12f else if (landing.targetKey == item.key) 1f else 0.35f
    LaunchedEffect(landing) {
        if (landing != null) {
            val end = ui.places.rect(Places.PICTURE + landing.targetKey)?.center
            if (end != null) {
                launch { scale.animateTo(target, Motion.drop()) }
                Animatable(state.dragPosition, Offset.VectorConverter).animateTo(end, Motion.drop()) {
                    state.dragPosition = value
                }
            }
            state.landed()
        } else {
            scale.animateTo(target, Motion.quick())
        }
    }
    Picture(
        ui, item, size,
        Modifier.absoluteOffset { (state.dragPosition - Offset(half, half)).round() }
            .graphicsLayer { scaleX = scale.value; scaleY = scale.value },
    )
}
