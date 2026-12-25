package dev.mirror.companion.home

import androidx.compose.animation.core.Animatable
import kotlin.math.abs

/** How far the app list is up: 0 is out of sight, 1 covers Home. It follows the finger, and springs to an end after it. */
class DrawerMotion(private val state: HomeState) {
    private val position = Animatable(0f)

    val shown: Float get() = position.value.coerceIn(0f, 1f)

    /** [part] of the screen's height, upwards. */
    suspend fun drag(part: Float) = position.snapTo((position.value + part).coerceIn(0f, 1f))

    /** The finger lifts. [speed] in screen heights a second, upwards. */
    suspend fun settle(speed: Float) {
        val opens = opens(state.query != null, shown, speed)
        if (opens != (state.query != null)) if (opens) state.openList() else state.closeList()
        position.animateTo(if (opens) 1f else 0f, Motion.quick(), speed)
    }

    /** The list was opened or closed in another way. */
    suspend fun follow() = position.animateTo(if (state.query != null) 1f else 0f, Motion.quick())

    /** Home goes out of sight, and has to be itself when it returns. */
    suspend fun closeNow() = position.snapTo(0f)

    companion object {
        /** Slower than this, the place decides. */
        private const val QUICK = 0.6f

        /** The part of the way that is enough. */
        private const val ENOUGH = 0.2f

        fun opens(wasOpen: Boolean, shown: Float, speed: Float): Boolean = when {
            abs(speed) > QUICK -> speed > 0
            wasOpen -> shown > 1 - ENOUGH
            else -> shown > ENOUGH
        }
    }
}
