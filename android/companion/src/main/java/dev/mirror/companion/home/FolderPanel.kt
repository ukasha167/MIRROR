package dev.mirror.companion.home

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.paneTitle
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import dev.mirror.companion.R

/** The open folder. It grows out of its icon and goes back into it. */
@Composable
fun FolderPanel(ui: HomeUi, screen: IntSize) {
    val open = ui.state.folder
    // The folder to draw while the panel closes.
    var last by remember { mutableStateOf(open) }
    if (open != null) last = open
    val icon = last?.let { ui.places.rect(Places.PICTURE + it.key) }
    val origin = if (icon == null || screen.width == 0 || screen.height == 0) TransformOrigin.Center else {
        TransformOrigin(icon.center.x / screen.width, icon.center.y / screen.height)
    }
    AnimatedVisibility(open != null, enter = fadeIn(Motion.quick()), exit = fadeOut(Motion.quick())) {
        // Dims the icons, and keeps clicks and swipes from them.
        Box(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.scrim.copy(alpha = 0.32f)).pointerInput(Unit) { })
    }
    AnimatedVisibility(
        open != null,
        enter = fadeIn(Motion.quick()) + scaleIn(Motion.open(), 0.2f, origin),
        exit = fadeOut(Motion.quick()) + scaleOut(Motion.quick(), 0.2f, origin),
    ) {
        BoxWithConstraints(Modifier.fillMaxSize().safeDrawingPadding().padding(16.dp), contentAlignment = Alignment.Center) {
            last?.let { Panel(ui, it, Modifier.widthIn(max = 420.dp).heightIn(max = maxHeight * 0.8f)) }
        }
    }
}

@Composable
private fun Panel(ui: HomeUi, folder: FolderItem, modifier: Modifier) {
    val state = ui.state
    val title = nameOf(ui, folder)
    val columns = folderColumns(state.layout)
    Surface(
        modifier.then(ui.places.track(Places.PANEL)).semantics { paneTitle = title },
        shape = RoundedCornerShape(32.dp),
        color = MaterialTheme.colorScheme.surfaceContainerHigh,
    ) {
        Column(Modifier.padding(16.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            FolderName(folder, ui.focus::requestFocus) { name -> state.change { it.renameFolder(folder.id, name) } }
            LazyVerticalGrid(GridCells.Fixed(columns), Modifier.padding(top = 8.dp)) {
                itemsIndexed(folder.apps, key = { _, app -> keyOf(app) }) { index, app ->
                    HomeIcon(
                        ui, AppItem(app), Area.Folder,
                        cursorHere = state.cursor == Cursor(Area.Folder, index),
                        label = MaterialTheme.colorScheme.onSurface,
                        modifier = Modifier.fillMaxWidth().animateItem(placementSpec = Motion.drop())
                            .height((state.layout.iconSize + 30 + 18 * state.layout.labelLines).dp),
                    )
                }
            }
        }
    }
}

/** The name, which can be edited in place. It is kept on Enter and when the folder closes. */
@Composable
private fun FolderName(folder: FolderItem, leave: () -> Unit, rename: (String) -> Unit) {
    var name by remember(folder.id) { mutableStateOf(folder.name) }
    val latest by rememberUpdatedState(rename)
    DisposableEffect(folder.id) { onDispose { latest(name) } }
    val hint = stringResource(R.string.home_folder_name)
    val style = MaterialTheme.typography.titleLarge.copy(
        color = MaterialTheme.colorScheme.onSurface,
        textAlign = TextAlign.Center,
    )
    BasicTextField(
        name,
        onValueChange = { name = it.take(FOLDER_NAME_LIMIT) },
        modifier = Modifier.fillMaxWidth().padding(8.dp).semantics { contentDescription = hint },
        singleLine = true,
        textStyle = style,
        cursorBrush = SolidColor(MaterialTheme.colorScheme.primary),
        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Done),
        keyboardActions = KeyboardActions(onDone = { latest(name); leave() }),
    ) { field ->
        Box(contentAlignment = Alignment.Center) {
            if (name.isEmpty()) {
                Text(stringResource(R.string.home_folder), color = MaterialTheme.colorScheme.onSurfaceVariant, style = style)
            }
            field()
        }
    }
}
