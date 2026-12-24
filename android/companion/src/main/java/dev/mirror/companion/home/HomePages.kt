package dev.mirror.companion.home

import androidx.compose.animation.core.animateIntOffsetAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.PagerDefaults
import androidx.compose.foundation.pager.PagerState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import dev.mirror.companion.R
import kotlin.math.roundToInt

@Composable
fun HomePager(ui: HomeUi, pager: PagerState, modifier: Modifier = Modifier) {
    val state = ui.state
    val layout = state.layout
    val pages = pagesOf(state.shown.grid, layout.pageSize)
    // One page on each side is ready, so a page never turns to empty icons. The rest hold nothing.
    HorizontalPager(
        pager,
        modifier.then(ui.places.track(Places.GRID)),
        beyondViewportPageCount = 1,
        flingBehavior = PagerDefaults.flingBehavior(pager, snapPositionalThreshold = PAGE_TURN),
        userScrollEnabled = state.drag == null && !state.covered,
    ) { page ->
        Cells(ui, pages.getOrElse(page) { emptyList() }, Area.Grid, page * layout.pageSize, layout.columns, layout.rows)
    }
}

/** Up to five icons, always there on every page. */
@Composable
fun Dock(ui: HomeUi, modifier: Modifier = Modifier) {
    val name = stringResource(R.string.home_dock)
    Box(
        modifier
            .widthIn(max = 560.dp)
            .fillMaxWidth()
            .height((ui.state.layout.iconSize + 26).dp)
            .background(MaterialTheme.colorScheme.surfaceContainer.copy(alpha = 0.72f), RoundedCornerShape(28.dp))
            .semantics { contentDescription = name }
            .padding(horizontal = 6.dp)
            .then(ui.places.track(Places.DOCK)),
    ) {
        val icons = ui.state.shown.dock
        Cells(ui, icons, Area.Dock, 0, HomeOrder.DOCK_SIZE, 1, indent = (HomeOrder.DOCK_SIZE - icons.size) / 2f)
    }
}

/** Icons in equal cells. An icon whose place changes springs there from where it is. */
@Composable
private fun Cells(
    ui: HomeUi,
    items: List<HomeItem>,
    area: Area,
    first: Int,
    columns: Int,
    rows: Int,
    indent: Float = 0f,
) {
    val density = LocalDensity.current
    val label = LocalWallpaperText.current.color.takeIf { area == Area.Grid }
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val width = constraints.maxWidth.toFloat() / columns
        val height = constraints.maxHeight.toFloat() / rows
        val cell = with(density) { Modifier.size(width.toDp(), height.toDp()) }
        items.forEachIndexed { index, item ->
            key(item.key) {
                val place by animateIntOffsetAsState(
                    IntOffset(((index % columns + indent) * width).roundToInt(), (index / columns * height).roundToInt()),
                    Motion.drop(), label = "place",
                )
                val here = ui.state.cursor == Cursor(area, first + index)
                HomeIcon(ui, item, area, here, label, Modifier.offset { place }.then(cell))
            }
        }
    }
}

@Composable
fun PageDots(pager: PagerState, modifier: Modifier = Modifier) {
    val color = LocalWallpaperText.current.color
    val name = stringResource(R.string.home_page, pager.currentPage + 1, pager.pageCount)
    Row(
        modifier.semantics { contentDescription = name },
        horizontalArrangement = Arrangement.spacedBy(7.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (pager.pageCount > 1) repeat(pager.pageCount) { page ->
            Box(Modifier.size(7.dp).background(color.copy(alpha = if (page == pager.currentPage) 1f else 0.4f), CircleShape))
        }
    }
}
