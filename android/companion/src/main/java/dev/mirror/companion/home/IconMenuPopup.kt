package dev.mirror.companion.home

import android.content.pm.ShortcutInfo
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.absoluteOffset
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import dev.mirror.companion.R
import kotlin.math.roundToInt

/** The menu of a long press or a right-click, next to its icon. */
@Composable
fun IconMenuPopup(ui: HomeUi) {
    val menu = ui.state.menu ?: return
    val place = ui.places.rect(menu.anchor) ?: return
    val item = menu.item
    val app = (item as? AppItem)?.app
    val shortcuts by produceState(emptyList<ShortcutInfo>(), app) {
        value = if (app == null) emptyList() else ui.actions.shortcuts(app)
    }
    val size = with(LocalDensity.current) { Modifier.size(place.width.toDp(), place.height.toDp()) }

    // Closes the menu first, so an app opens over Home and not over its menu.
    fun choose(action: () -> Unit) {
        ui.state.closeMenu()
        action()
    }

    Box(Modifier.absoluteOffset { IntOffset(place.left.roundToInt(), place.top.roundToInt()) }.then(size)) {
        DropdownMenu(expanded = true, onDismissRequest = ui.state::closeMenu, Modifier.widthIn(min = 200.dp)) {
            if (app != null) {
                for (shortcut in shortcuts) {
                    val label = (shortcut.longLabel ?: shortcut.shortLabel)?.toString() ?: continue
                    Choice(label) { choose { ui.actions.openShortcut(app, shortcut) } }
                }
                if (shortcuts.isNotEmpty()) HorizontalDivider()
            }
            MoveChoices(ui, menu, ::choose)
        }
    }
}

/** Where the icon can go. */
@Composable
private fun MoveChoices(ui: HomeUi, menu: IconMenu, choose: (() -> Unit) -> Unit) {
    val state = ui.state
    val item = menu.item
    val spot = state.order.spotOf(item.key)
    val app = (item as? AppItem)?.app
    val inList = menu.anchor.startsWith(Places.RESULT)
    val gridEnd = Spot(Area.Grid, state.order.grid.size)
    if (inList && app != null && spot?.area != Area.Grid) {
        Choice(stringResource(R.string.home_add_to_home)) { choose { state.change { it.add(app, gridEnd) } } }
    }
    if (menu.folderId != null && item is AppItem) {
        Choice(stringResource(R.string.home_take_out)) { choose { state.change { it.takeOut(menu.folderId, item.app) } } }
    }
    if ((spot?.area == Area.Grid || inList && spot == null) && state.order.dock.size < HomeOrder.DOCK_SIZE) {
        Choice(stringResource(R.string.home_add_to_dock)) {
            val end = Spot(Area.Dock, HomeOrder.DOCK_SIZE)
            choose { state.change { if (app == null) it.move(item.key, end) else it.add(app, end) } }
        }
    }
    if (app != null && spot != null) {
        val name = if (spot.area == Area.Dock) R.string.home_remove_from_dock else R.string.home_remove_from_home
        Choice(stringResource(name)) { choose { state.change { it.remove(app) } } }
    }
    if (item is FolderItem) {
        Choice(stringResource(R.string.home_remove_folder)) { choose { state.change { it.removeFolder(item.id) } } }
    }
}

@Composable
private fun Choice(label: String, onClick: () -> Unit) = DropdownMenuItem(text = { Text(label) }, onClick = onClick)
