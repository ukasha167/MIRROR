package dev.mirror.companion.home

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.systemBars
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.pager.PagerState
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import dev.mirror.companion.R
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.launch

/** Home as the user sees it. [homePresses] goes up each time the user asks for Home while nothing covers it. */
@Composable
fun HomeScreen(ui: HomeUi, homePresses: Int) {
    val state = ui.state
    val scope = rememberCoroutineScope()
    val focus = ui.focus
    val haptics = LocalHapticFeedback.current
    val rtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    val pager = rememberPagerState { pagesOf(state.shown.grid, state.layout.pageSize).size }
    var size by remember { mutableStateOf(IntSize.Zero) }
    val showPage: (Int) -> Unit = { page ->
        val target = page.coerceIn(0, pager.pageCount - 1)
        if (target != pager.targetPage) scope.launch { pager.animateScrollToPage(target, animationSpec = Motion.quick()) }
    }
    val dropAt by rememberUpdatedState { point: Offset ->
        ui.places.dropAt(point, state, pager.currentPage, rtl)
    }

    BackHandler { state.closeOne() }
    LaunchedEffect(state.covered) { if (!state.covered) focus.requestFocus() }
    LaunchedEffect(homePresses) { if (homePresses > 0) showPage(0) }
    DragHelp(ui, pager, size, rtl, showPage) { dropAt(it) }

    Box(
        Modifier.fillMaxSize()
            .onSizeChanged { size = it }
            .onKeyEvent { ui.keys.onKey(it, pager.targetPage, rtl, showPage, focus::requestFocus) }
            .focusRequester(focus)
            .focusable()
            .wheelPaging(pager, scope, rtl, { !state.covered && state.drag == null }, state::openList)
            .iconGestures(state, ui.places, ui.actions, { haptics.performHapticFeedback(HapticFeedbackType.LongPress) }) { dropAt(it) },
    ) {
        Box(
            Modifier.fillMaxSize()
                .graphicsLayer { alpha = (1 - 1.5f * ui.drawer.shown).coerceAtLeast(0f) }
                .pullsDrawer(ui, size, enabled = !state.covered && state.drag == null),
        ) { Icons(ui, pager) }
        FolderPanel(ui, size)
        AppDrawer(ui, size)
        DragLayer(ui)
        IconMenuPopup(ui)
        Message(state, Modifier.align(Alignment.BottomCenter))
    }
}

@Composable
private fun Icons(ui: HomeUi, pager: PagerState) {
    val state = ui.state
    val fontScale = LocalDensity.current.fontScale
    val width = LocalConfiguration.current.screenWidthDp
    val margin = if (width >= 840) 48 else if (width >= 600) 24 else 10
    // Without the keyboard, which only the search and the folder name make room for.
    val bars = WindowInsets.systemBars.union(WindowInsets.displayCutout)
    // TalkBack must not reach the icons under an open folder or the search.
    val hidden = if (state.covered) Modifier.clearAndSetSemantics { } else Modifier
    BoxWithConstraints(Modifier.fillMaxSize().then(hidden).windowInsetsPadding(bars).padding(horizontal = margin.dp, vertical = 10.dp)) {
        val searchHeight = 48 * fontScale.coerceIn(1f, 1.5f)
        val iconSize = HomeLayout.forSize(width.toFloat(), 0f, fontScale).iconSize
        val gridHeight = maxHeight.value - searchHeight - DOTS_HEIGHT - iconSize - DOCK_SPACE
        val layout = HomeLayout.forSize(width.toFloat(), gridHeight, fontScale)
        SideEffect { state.layout = layout }
        Column(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally) {
            HomePager(ui, pager, Modifier.weight(1f).fillMaxWidth())
            PageDots(pager, Modifier.height(DOTS_HEIGHT.dp))
            Box(Modifier.height(searchHeight.dp), contentAlignment = Alignment.Center) { SearchButton { state.search("") } }
            Dock(ui, Modifier.padding(top = 8.dp))
        }
    }
}

private const val DOTS_HEIGHT = 20

/** The dock's height besides its icons, and the gap above it. */
private const val DOCK_SPACE = 34

@Composable
private fun SearchButton(onClick: () -> Unit) {
    Surface(
        Modifier.clip(CircleShape).clickable(onClick = onClick),
        shape = CircleShape,
        color = MaterialTheme.colorScheme.surfaceContainer.copy(alpha = 0.72f),
    ) {
        Text(
            stringResource(R.string.home_search),
            Modifier.padding(horizontal = 20.dp, vertical = 9.dp),
            color = MaterialTheme.colorScheme.onSurface,
            style = MaterialTheme.typography.labelLarge,
        )
    }
}

/** While an icon is dragged: makes room for it after a short stop, and turns the page at the edges. */
@Composable
private fun DragHelp(
    ui: HomeUi,
    pager: PagerState,
    size: IntSize,
    rtl: Boolean,
    showPage: (Int) -> Unit,
    dropAt: (Offset) -> DropTarget,
) {
    val state = ui.state
    if (state.drag == null) return
    val edge = with(LocalDensity.current) { 24.dp.toPx() }
    LaunchedEffect(Unit) {
        snapshotFlow {
            val still = state.drag?.folderId == null && !pager.isScrollInProgress
            if (still) dropAt(state.dragPosition) else null
        }.collectLatest { target ->
            delay(if (target is DropTarget.Onto) 60 else 140)
            if (target != null) state.dragOver(target)
        }
    }
    LaunchedEffect(size, rtl) {
        snapshotFlow {
            val x = state.dragPosition.x
            val side = if (x < edge) -1 else if (x > size.width - edge) 1 else 0
            if (state.drag?.folderId != null) 0 else if (rtl) -side else side
        }.collectLatest { side ->
            while (side != 0) {
                delay(600)
                showPage(pager.currentPage + side)
            }
        }
    }
}

@Composable
private fun Message(state: HomeState, modifier: Modifier) {
    val message = state.message ?: return
    LaunchedEffect(message) {
        delay(6000)
        state.message = null
    }
    Surface(
        modifier.safeDrawingPadding().padding(24.dp).heightIn(min = 48.dp).semantics { liveRegion = LiveRegionMode.Polite },
        shape = MaterialTheme.shapes.large,
        color = MaterialTheme.colorScheme.inverseSurface,
    ) {
        val text = when (message) {
            HomeMessage.CannotOpen -> R.string.home_cannot_open
        }
        Text(stringResource(text), Modifier.padding(16.dp), MaterialTheme.colorScheme.inverseOnSurface)
    }
}
