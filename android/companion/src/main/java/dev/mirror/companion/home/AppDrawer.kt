package dev.mirror.companion.home

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.foundation.hoverable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsHoveredAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.itemsIndexed
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextField
import androidx.compose.material3.TextFieldDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.nestedscroll.NestedScrollConnection
import androidx.compose.ui.input.nestedscroll.NestedScrollSource
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.onLongClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.Velocity
import androidx.compose.ui.unit.dp
import dev.mirror.companion.R
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch

/** A finger that moves up or down takes the app list with it. */
@Composable
fun Modifier.pullsDrawer(ui: HomeUi, size: IntSize, enabled: Boolean): Modifier {
    val scope = rememberCoroutineScope()
    val height = size.height.coerceAtLeast(1)
    return draggable(
        rememberDraggableState { by -> scope.launch { ui.drawer.drag(-by / height) } },
        Orientation.Vertical, enabled,
        onDragStopped = { speed -> ui.drawer.settle(-speed / height) },
    )
}

/** Every app by name, with the search on top. It is always there, below the screen, so that it opens without a pause. */
@Composable
fun AppDrawer(ui: HomeUi, size: IntSize) {
    val state = ui.state
    val open = state.query != null
    LaunchedEffect(open) { ui.drawer.follow() }
    // TalkBack must not find it below the screen.
    val hidden = if (open) Modifier else Modifier.clearAndSetSemantics { }
    val margin = if (size.width / LocalDensity.current.density >= 600) 24 else 10
    Column(
        Modifier.fillMaxSize()
            .graphicsLayer {
                translationY = (1 - ui.drawer.shown) * this.size.height
                alpha = if (ui.drawer.shown > 0) 1f else 0f
            }
            .background(MaterialTheme.colorScheme.surface.copy(alpha = 0.95f), RoundedCornerShape(topStart = 28.dp, topEnd = 28.dp))
            .then(hidden)
            .pullsDrawer(ui, size, enabled = open)
            .windowInsetsPadding(WindowInsets.safeDrawing)
            .padding(horizontal = margin.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        SearchField(ui)
        Results(ui, size)
    }
}

@Composable
private fun SearchField(ui: HomeUi) {
    val state = ui.state
    val text = state.query.orEmpty()
    // Letters typed before the field had the keyboard arrive through the state, so the caret follows them.
    var field by remember { mutableStateOf(TextFieldValue(text, TextRange(text.length))) }
    if (field.text != text) field = TextFieldValue(text, TextRange(text.length))
    val focus = remember { FocusRequester() }
    LaunchedEffect(state.typing) { if (state.typing) focus.requestFocus() }
    TextField(
        field,
        onValueChange = {
            val changed = it.text != field.text
            field = it
            if (changed) state.search(it.text)
        },
        modifier = Modifier.padding(horizontal = 6.dp, vertical = 12.dp).widthIn(max = 560.dp).fillMaxWidth()
            .focusRequester(focus)
            .onPreviewKeyEvent(ui.keys::onSearchKey),
        enabled = state.query != null,
        placeholder = { Text(stringResource(R.string.home_search)) },
        singleLine = true,
        shape = CircleShape,
        colors = TextFieldDefaults.colors(
            focusedIndicatorColor = Color.Transparent,
            unfocusedIndicatorColor = Color.Transparent,
            disabledIndicatorColor = Color.Transparent,
        ),
        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Go),
        keyboardActions = KeyboardActions(onGo = { ui.actions.openResult() }),
    )
}

@Composable
private fun Results(ui: HomeUi, size: IntSize) {
    val state = ui.state
    val results = remember(state.query, state.apps) { state.results }
    if (results.isEmpty()) {
        if (!state.query.isNullOrBlank()) {
            Text(stringResource(R.string.home_no_results), Modifier.padding(24.dp), MaterialTheme.colorScheme.onSurfaceVariant)
        }
        return
    }
    val list = rememberLazyGridState()
    // The next time and every new search start at the top.
    LaunchedEffect(state.query) { list.scrollToItem(0) }
    LaunchedEffect(state.result) {
        val visible = list.layoutInfo.visibleItemsInfo.map { it.index }
        if (state.result >= 0 && state.result !in visible.drop(state.layout.columns).dropLast(state.layout.columns)) {
            list.animateScrollToItem((state.result - state.layout.columns).coerceAtLeast(0))
        }
    }
    val scope = rememberCoroutineScope()
    val pull = remember(ui, size, scope) { PullDown(ui.drawer, size.height.coerceAtLeast(1).toFloat(), scope) }
    LazyVerticalGrid(
        GridCells.Fixed(state.layout.columns),
        Modifier.fillMaxSize().nestedScroll(pull),
        list,
        contentPadding = PaddingValues(bottom = 16.dp),
    ) {
        itemsIndexed(results, key = { _, app -> keyOf(app.id) }) { index, app -> Result(ui, app, index == state.result) }
    }
}

/** At the top of the list, a finger that goes on downwards closes it. */
private class PullDown(private val drawer: DrawerMotion, private val height: Float, private val scope: CoroutineScope) : NestedScrollConnection {
    private var isPulled = false

    override fun onPreScroll(available: Offset, source: NestedScrollSource): Offset {
        if (!isPulled || available.y >= 0 || source != NestedScrollSource.UserInput) return Offset.Zero
        scope.launch { drawer.drag(-available.y / height) }
        if (drawer.shown >= 1f) isPulled = false
        return Offset(0f, available.y)
    }

    override fun onPostScroll(consumed: Offset, available: Offset, source: NestedScrollSource): Offset {
        if (available.y <= 0 || source != NestedScrollSource.UserInput) return Offset.Zero
        isPulled = true
        scope.launch { drawer.drag(-available.y / height) }
        return Offset(0f, available.y)
    }

    override suspend fun onPreFling(available: Velocity): Velocity {
        if (!isPulled) return Velocity.Zero
        isPulled = false
        drawer.settle(-available.y / height)
        return available
    }
}

/** Clicks and drags come through [iconGestures], as for every icon. */
@Composable
private fun Result(ui: HomeUi, app: AppInfo, selected: Boolean) {
    val state = ui.state
    val key = keyOf(app.id)
    val open = stringResource(R.string.home_open)
    val options = stringResource(R.string.home_options)
    val interaction = remember { MutableInteractionSource() }
    val hovered by interaction.collectIsHoveredAsState()
    val colors = MaterialTheme.colorScheme
    val shape = RoundedCornerShape(20.dp)
    val back = when {
        selected -> colors.secondaryContainer
        hovered || state.pressed == key -> colors.surfaceContainerHighest.copy(alpha = 0.6f)
        else -> Color.Transparent
    }
    Column(
        Modifier.fillMaxWidth()
            .height((state.layout.iconSize + 22 + 20 * LocalDensity.current.fontScale * state.layout.labelLines).dp)
            .then(ui.places.track(Places.RESULT + key))
            .hoverable(interaction)
            .clearAndSetSemantics {
                role = Role.Button
                contentDescription = app.spokenLabel
                this.selected = selected
                onClick(open) { ui.actions.launch(app.id); true }
                onLongClick(options) { state.openMenu(AppItem(app.id), Places.RESULT + key); true }
            }
            .padding(2.dp)
            .background(back, shape)
            .then(if (selected) Modifier.border(2.dp, colors.primary, shape) else Modifier),
        verticalArrangement = Arrangement.spacedBy(5.dp, Alignment.CenterVertically),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Picture(ui, AppItem(app.id), state.layout.iconSize.dp, ui.places.track(Places.FOUND + key))
        Text(
            app.label,
            Modifier.padding(horizontal = 4.dp),
            color = colors.onSurface,
            textAlign = TextAlign.Center,
            maxLines = state.layout.labelLines,
            overflow = TextOverflow.Ellipsis,
            style = MaterialTheme.typography.labelMedium,
        )
    }
}
