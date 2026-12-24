package dev.mirror.companion.home

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextField
import androidx.compose.material3.TextFieldDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.unit.dp
import dev.mirror.companion.R

@Composable
fun SearchPanel(ui: HomeUi) {
    val open = ui.state.query != null
    AnimatedVisibility(
        open,
        enter = fadeIn(Motion.quick()) + slideInVertically(Motion.open()) { it / 12 },
        exit = fadeOut(Motion.quick()),
    ) {
        Surface(Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.surface.copy(alpha = 0.94f)) {
            Column(
                Modifier.fillMaxSize().safeDrawingPadding().padding(16.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                if (open) {
                    SearchField(ui)
                    Results(ui)
                }
            }
        }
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
    LaunchedEffect(Unit) { focus.requestFocus() }
    TextField(
        field,
        onValueChange = {
            val changed = it.text != field.text
            field = it
            if (changed) state.search(it.text)
        },
        modifier = Modifier.widthIn(max = 560.dp).fillMaxWidth()
            .then(ui.places.track(Places.PANEL))
            .focusRequester(focus)
            .onPreviewKeyEvent(ui.keys::onSearchKey),
        placeholder = { Text(stringResource(R.string.home_search)) },
        singleLine = true,
        shape = CircleShape,
        colors = TextFieldDefaults.colors(
            focusedIndicatorColor = Color.Transparent,
            unfocusedIndicatorColor = Color.Transparent,
        ),
        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Go),
        keyboardActions = KeyboardActions(onGo = { ui.actions.openResult() }),
    )
}

@Composable
private fun Results(ui: HomeUi) {
    val state = ui.state
    val results = remember(state.query, state.apps) { state.results }
    if (results.isEmpty()) {
        if (!state.query.isNullOrBlank()) {
            Text(stringResource(R.string.home_no_results), Modifier.padding(24.dp), MaterialTheme.colorScheme.onSurfaceVariant)
        }
        return
    }
    val list = rememberLazyListState()
    LaunchedEffect(state.result, results) {
        val visible = list.layoutInfo.visibleItemsInfo
        val whole = visible.drop(1).dropLast(1).any { it.index == state.result }
        if (!whole) list.animateScrollToItem((state.result - 1).coerceAtLeast(0))
    }
    LazyColumn(Modifier.widthIn(max = 560.dp).fillMaxWidth(), list) {
        itemsIndexed(results, key = { _, app -> keyOf(app.id) }) { index, app ->
            Result(ui, app, index == state.result)
        }
    }
}

/** Clicks come through [iconGestures], as for every icon. */
@Composable
private fun Result(ui: HomeUi, app: AppInfo, selected: Boolean) {
    val open = stringResource(R.string.home_open)
    val back = if (selected) MaterialTheme.colorScheme.secondaryContainer else Color.Transparent
    Row(
        Modifier.fillMaxWidth()
            .then(ui.places.track(Places.RESULT + keyOf(app.id)))
            .background(back, RoundedCornerShape(20.dp))
            .clearAndSetSemantics {
                role = Role.Button
                contentDescription = app.spokenLabel
                this.selected = selected
                onClick(open) { ui.actions.launch(app.id); true }
            }
            .padding(horizontal = 12.dp, vertical = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(16.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Picture(ui, AppItem(app.id), 44.dp)
        Text(app.label, color = MaterialTheme.colorScheme.onSurface, style = MaterialTheme.typography.bodyLarge)
    }
}
