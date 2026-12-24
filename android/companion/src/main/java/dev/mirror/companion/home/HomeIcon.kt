package dev.mirror.companion.home

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.hoverable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsHoveredAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.onLongClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import dev.mirror.companion.R

/**
 * One cell: the picture and the name. Clicks and drags are handled for all cells together in
 * [iconGestures]. What is here for actions is for TalkBack and Switch Access.
 */
@Composable
fun HomeIcon(ui: HomeUi, item: HomeItem, area: Area, cursorHere: Boolean, label: Color?, modifier: Modifier = Modifier) {
    val state = ui.state
    val prefix = if (area == Area.Folder) Places.IN_FOLDER else Places.CELL
    val interaction = remember { MutableInteractionSource() }
    val hovered by interaction.collectIsHoveredAsState()
    val joining = state.drag?.onto == item.key
    val hidden = state.drag?.item?.key == item.key || state.landing?.let { it.item.key == item.key && it.targetKey == item.key } == true
    val scale by animateFloatAsState(
        when {
            joining -> 1.15f
            state.pressed == item.key -> 0.92f
            else -> 1f
        },
        Motion.quick(), label = "press",
    )
    val colors = MaterialTheme.colorScheme
    val back = when {
        cursorHere -> colors.primaryContainer.copy(alpha = 0.6f)
        hovered || joining -> colors.surfaceContainerHighest.copy(alpha = 0.45f)
        else -> Color.Transparent
    }
    val shape = RoundedCornerShape(20.dp)
    Column(
        modifier
            .then(ui.places.track(prefix + item.key))
            .hoverable(interaction)
            .iconSemantics(ui, item, area)
            .padding(2.dp)
            .background(back, shape)
            .then(if (cursorHere) Modifier.border(2.dp, colors.primary, shape) else Modifier)
            .alpha(if (hidden) 0f else 1f),
        verticalArrangement = Arrangement.spacedBy(5.dp, Alignment.CenterVertically),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        val size = state.layout.iconSize.dp
        Picture(
            ui, item, size,
            ui.places.track(Places.PICTURE + item.key).graphicsLayer { scaleX = scale; scaleY = scale },
        )
        if (label != null) Text(
            nameOf(ui, item),
            Modifier.padding(horizontal = 4.dp),
            color = label,
            textAlign = TextAlign.Center,
            maxLines = state.layout.labelLines,
            overflow = TextOverflow.Ellipsis,
            style = MaterialTheme.typography.labelMedium.copy(shadow = LocalWallpaperText.current.shadow.takeIf { area == Area.Grid }),
        )
    }
}

@Composable
fun nameOf(ui: HomeUi, item: HomeItem): String = when (item) {
    is AppItem -> ui.state.apps[item.app]?.label ?: item.app.packageName
    is FolderItem -> item.name.ifEmpty { stringResource(R.string.home_folder) }
}

/** The picture of an app, or the first four of a folder. */
@Composable
fun Picture(ui: HomeUi, item: HomeItem, size: Dp, modifier: Modifier = Modifier) {
    when (item) {
        is AppItem -> AppPicture(ui, item.app, size, modifier)
        is FolderItem -> Column(
            modifier.size(size)
                .background(MaterialTheme.colorScheme.secondaryContainer.copy(alpha = 0.85f), RoundedCornerShape(size * 0.3f))
                .padding(size * 0.14f),
            verticalArrangement = Arrangement.SpaceBetween,
        ) {
            for (pair in item.apps.take(4).chunked(2)) {
                Row(horizontalArrangement = Arrangement.spacedBy(size * 0.06f)) {
                    for (app in pair) AppPicture(ui, app, size * 0.33f)
                }
            }
        }
    }
}

@Composable
private fun AppPicture(ui: HomeUi, app: AppId, size: Dp, modifier: Modifier = Modifier) {
    val pixels = with(LocalDensity.current) { size.roundToPx() }
    val image = ui.icons.load(app, pixels).value
    val paused = ui.state.apps[app]?.paused == true
    Box(modifier.size(size)) {
        if (image == null) {
            Box(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.35f), CircleShape))
        } else {
            Image(image, contentDescription = null, Modifier.fillMaxSize(), alpha = if (paused) 0.45f else 1f)
        }
    }
}

@Composable
private fun Modifier.iconSemantics(ui: HomeUi, item: HomeItem, area: Area): Modifier {
    val state = ui.state
    val app = (item as? AppItem)?.app?.let(state.apps::get)
    val spoken = if (item is FolderItem) {
        pluralStringResource(R.plurals.home_folder_apps, item.apps.size, nameOf(ui, item), item.apps.size)
    } else {
        app?.spokenLabel ?: nameOf(ui, item)
    }
    val open = stringResource(R.string.home_open)
    val options = stringResource(R.string.home_options)
    val paused = stringResource(R.string.home_paused)
    val back = stringResource(R.string.home_move_back)
    val forward = stringResource(R.string.home_move_forward)
    val join = stringResource(R.string.home_join_next)
    return clearAndSetSemantics {
        role = Role.Button
        contentDescription = spoken
        if (app?.paused == true) stateDescription = paused
        onClick(open) { ui.actions.open(item); true }
        onLongClick(options) {
            state.openMenu(item, (if (area == Area.Folder) Places.IN_FOLDER else Places.CELL) + item.key)
            true
        }
        if (area != Area.Folder) customActions = buildList {
            add(CustomAccessibilityAction(back) { state.change { it.nudge(item.key, -1) }; true })
            add(CustomAccessibilityAction(forward) { state.change { it.nudge(item.key, 1) }; true })
            val next = state.order.list(area).let { list -> list.getOrNull(list.indexOf(item) + 1) }
            if (item is AppItem && next != null) {
                add(CustomAccessibilityAction(join) { state.change { it.combine(item.key, next.key, "") }; true })
            }
        }
    }
}
