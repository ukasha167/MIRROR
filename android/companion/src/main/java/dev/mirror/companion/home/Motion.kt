package dev.mirror.companion.home

import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.SpringSpec
import androidx.compose.animation.core.spring
import kotlin.math.PI

/**
 * Springs written as response (seconds) and damping, as designers give them.
 *
 * Compose carries the speed over when a target changes half way, so each one can be
 * interrupted. It also reads Android's animation scale: with "Remove animations" on, every
 * spring jumps to its end.
 */
object Motion {
    /** A panel that opens: the folder and the search. */
    fun <T> open(): SpringSpec<T> = of(0.45, 0.85f)

    /** An icon that lands, or makes room for another. */
    fun <T> drop(): SpringSpec<T> = of(0.35, 0.75f)

    /** Small answers to the pointer, and turning a page. */
    fun <T> quick(): SpringSpec<T> = of(0.3, 0.9f)

    private fun <T> of(response: Double, damping: Float): SpringSpec<T> =
        spring(damping, stiffness(response), null)

    /** For a mass of 1. */
    internal fun stiffness(response: Double): Float {
        val speed = 2 * PI / response
        return (speed * speed).toFloat().coerceAtLeast(Spring.StiffnessVeryLow)
    }
}
