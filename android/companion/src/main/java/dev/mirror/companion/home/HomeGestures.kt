package dev.mirror.companion.home

import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.pager.PagerState
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.input.pointer.AwaitPointerEventScope
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.PointerEventType
import androidx.compose.ui.input.pointer.PointerId
import androidx.compose.ui.input.pointer.PointerInputChange
import androidx.compose.ui.input.pointer.PointerType
import androidx.compose.ui.input.pointer.changedToDown
import androidx.compose.ui.input.pointer.changedToUp
import androidx.compose.ui.input.pointer.isSecondaryPressed
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlin.math.abs

private enum class Press { Up, Moved, Cancelled }

/**
 * Click, long press, right-click and drag for every icon, on the element that holds them all.
 * An icon that is dragged to another page leaves the screen, and a gesture that belonged to
 * the icon would end there.
 *
 * - Finger: hold for the menu, then move to drag. A quick move belongs to the pages.
 * - Mouse: press and move drags at once, the right button opens the menu.
 */
fun Modifier.iconGestures(
    state: HomeState,
    places: Places,
    actions: HomeActions,
    onHold: () -> Unit,
    dropAt: (Offset) -> DropTarget,
): Modifier = pointerInput(state, places, actions) {
    awaitEachGesture {
        val down = awaitDown()
        val right = currentEvent.buttons.isSecondaryPressed
        val prefix = when {
            state.query != null -> Places.RESULT
            state.folder != null -> Places.IN_FOLDER
            else -> Places.CELL
        }
        val key = places.keyAt(down.position, prefix)
        val item = key?.let(state::itemFor)
        state.landed()
        state.message = null
        if (item == null) {
            val outside = state.query == null && places.rect(Places.PANEL)?.contains(down.position) != true
            if (awaitRelease(down, viewConfiguration.touchSlop) == Press.Up && outside) state.closeOne()
            return@awaitEachGesture
        }
        if (right) {
            down.consume()
            state.openMenu(item, prefix + key)
            return@awaitEachGesture
        }
        state.pressed = key
        try {
            val mouse = down.type == PointerType.Mouse
            val slop = viewConfiguration.touchSlop
            val press = if (mouse) awaitRelease(down, slop / 2) else {
                withTimeoutOrNull(viewConfiguration.longPressTimeoutMillis) { awaitRelease(down, slop) }
            }
            when (press) {
                Press.Up -> actions.open(item)
                Press.Moved -> if (mouse) awaitDrag(down.id, item, down.position, state, places, dropAt)
                Press.Cancelled -> Unit
                null -> {
                    onHold()
                    state.openMenu(item, prefix + key)
                    val moved = awaitMoveAfterHold(down, slop)
                    if (moved) awaitDrag(down.id, item, down.position, state, places, dropAt)
                }
            }
        } finally {
            state.pressed = null
        }
    }
}

private fun HomeState.itemFor(key: String): HomeItem? =
    shown.find(key) ?: apps.keys.firstOrNull { keyOf(it) == key }?.let(::AppItem)

/** Any button and any finger, as long as nothing on top has used the press. */
private suspend fun AwaitPointerEventScope.awaitDown(): PointerInputChange {
    while (true) awaitPointerEvent().changes.firstOrNull { it.changedToDown() }?.let { return it }
}

private suspend fun AwaitPointerEventScope.awaitRelease(down: PointerInputChange, slop: Float): Press {
    while (true) {
        val change = awaitPointerEvent().changes.firstOrNull { it.id == down.id } ?: return Press.Cancelled
        if (change.changedToUp()) {
            change.consume()
            return Press.Up
        }
        if (change.isConsumed || !change.pressed) return Press.Cancelled
        if ((change.position - down.position).getDistance() > slop) return Press.Moved
    }
}

/** From here on Home takes every event before the pages see it. True when the finger moved. */
private suspend fun AwaitPointerEventScope.awaitMoveAfterHold(down: PointerInputChange, slop: Float): Boolean {
    while (true) {
        val change = awaitPointerEvent(PointerEventPass.Initial).changes.firstOrNull { it.id == down.id } ?: return false
        change.consume()
        if (!change.pressed) return false
        if ((change.position - down.position).getDistance() > slop) return true
    }
}

private suspend fun AwaitPointerEventScope.awaitDrag(
    id: PointerId,
    item: HomeItem,
    from: Offset,
    state: HomeState,
    places: Places,
    dropAt: (Offset) -> DropTarget,
) {
    state.startDrag(item, from)
    try {
        while (true) {
            val change = awaitPointerEvent(PointerEventPass.Initial).changes.firstOrNull { it.id == id } ?: return
            if (change.changedToUp()) {
                change.consume()
                if (state.drag?.folderId == null) state.dragOver(dropAt(change.position))
                state.drop()
                return
            }
            if (!change.pressed) return
            change.consume()
            // Escape or a change of the apps has ended the drag. Wait for the finger to leave.
            if (state.drag == null) continue
            state.dragPosition = change.position
            if (state.drag?.folderId != null) dragInsideFolder(change.position, item, state, places)
        }
    } finally {
        if (state.drag != null) state.cancelDrag()
    }
}

private fun dragInsideFolder(point: Offset, item: HomeItem, state: HomeState, places: Places) {
    if (places.rect(Places.PANEL)?.contains(point) != true) return state.dragOutOfFolder()
    val over = places.keyAt(point, Places.IN_FOLDER) ?: return
    if (over == item.key) return
    val index = state.folder?.apps?.indexOfFirst { keyOf(it) == over } ?: return
    if (index >= 0) state.dragInFolder(index)
}

/**
 * The pages follow a mouse wheel and settle when it goes quiet. The Mac's trackpad comes as a finger,
 * which the pager itself follows. With one page the wheel opens the app list.
 */
fun Modifier.wheelPaging(pager: PagerState, scope: CoroutineScope, rtl: Boolean, enabled: () -> Boolean, openList: () -> Unit): Modifier =
    pointerInput(pager, rtl) {
        var settle: Job? = null
        var quiet = true
        var start = 0
        val axis = ScrollAxis()
        awaitPointerEventScope {
            while (true) {
                val event = awaitPointerEvent(PointerEventPass.Initial)
                if (event.type != PointerEventType.Scroll || !enabled()) continue
                val delta = event.changes.first().scrollDelta
                event.changes.forEach { it.consume() }
                val across = if (rtl) -delta.x else delta.x
                if (pager.pageCount <= 1) {
                    if (delta.y > abs(across)) openList()
                    continue
                }
                if (quiet) start = pager.targetPage
                val along = axis.along(across, delta.y, isFirst = quiet)
                quiet = false
                settle?.cancel()
                val width = pager.layoutInfo.pageSize.coerceAtLeast(1)
                val position = pager.currentPage + pager.currentPageOffsetFraction
                val next = (position + along * SCROLL_STEP.toPx() / width).coerceIn(start - 1f, start + 1f)
                pager.dispatchRawDelta((next - position) * width)
                settle = scope.launch {
                    delay(QUIET_MILLIS)
                    quiet = true
                    val now = pager.currentPage + pager.currentPageOffsetFraction
                    pager.animateScrollToPage(pageAfterScroll(start, now, pager.pageCount), animationSpec = Motion.quick())
                }
            }
        }
    }

/** How far one unit of scroll moves the page. Compose uses the same distance for its lists. */
private val SCROLL_STEP = 64.dp
private const val QUIET_MILLIS = 90L
