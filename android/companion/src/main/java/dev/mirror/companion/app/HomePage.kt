package dev.mirror.companion.app

import android.text.format.DateUtils
import androidx.annotation.DrawableRes
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CornerSize
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ButtonShapes
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import dev.mirror.companion.R
import dev.mirror.companion.mac.MacState
import dev.mirror.companion.mac.Moving
import dev.mirror.companion.mac.Reach

/** What the buttons of Home do. */
class HomeActions(val sendFiles: () -> Unit, val sendClipboard: () -> Unit, val notifications: () -> Unit, val disconnect: () -> Unit, val scan: () -> Unit)

/** `isWide`: a tablet or an open foldable, where the card and the buttons stand side by side. */
@Composable
fun HomePage(mac: MacState, moving: Moving?, isWide: Boolean, actions: HomeActions, now: Long = System.currentTimeMillis(), snackbar: @Composable () -> Unit = {}) {
    Scaffold(snackbarHost = snackbar) { room ->
        Box(Modifier.fillMaxSize().padding(room).verticalScroll(rememberScrollState()), if (isWide) Alignment.Center else Alignment.TopCenter) {
            val card = @Composable { side: Modifier -> MacCard(mac, detail(mac, now), side) }
            val rest = @Composable { side: Modifier -> Column(side, Arrangement.spacedBy(16.dp)) {
                HomeButtons(mac.reach == Reach.CONNECTED, actions)
                moving?.let { MovingCard(it) }
                // The Mac may have forgotten this phone, and the phone cannot know it.
                if (mac.reach != Reach.CONNECTED) OutlinedButton(actions.scan, Modifier.fillMaxWidth()) { Text(stringResource(R.string.scan_button)) }
                if (mac.sessions > 0) OutlinedButton(actions.disconnect, Modifier.fillMaxWidth()) { Text(stringResource(R.string.disconnect)) }
            } }
            if (isWide) Row(Modifier.widthIn(max = 1080.dp).padding(32.dp), Arrangement.spacedBy(32.dp), Alignment.CenterVertically) {
                card(Modifier.weight(1f))
                rest(Modifier.weight(1f))
            } else Column(Modifier.widthIn(max = PAGE_WIDTH).padding(16.dp), Arrangement.spacedBy(16.dp)) {
                card(Modifier)
                rest(Modifier)
            }
        }
    }
}

@Composable
private fun detail(mac: MacState, now: Long): String = when {
    mac.sessions > 0 -> pluralStringResource(R.plurals.detail_in_use, mac.sessions, mac.sessions)
    mac.reach == Reach.CONNECTED -> stringResource(R.string.detail_connected)
    mac.reach == Reach.NEARBY -> stringResource(R.string.detail_nearby)
    mac.lastSeen > 0 -> stringResource(R.string.detail_away_seen,
        DateUtils.getRelativeTimeSpanString(mac.lastSeen, now, DateUtils.MINUTE_IN_MILLIS).toString())
    else -> stringResource(R.string.detail_away)
}

/** From this text size on, a long word does not fit into a third of a phone's width any more. */
internal const val LARGE_TEXT = 1.3f

/** Three buttons that touch each other, and round off while pressed. With large text they stand one below the other. */
@Composable
private fun HomeButtons(isConnected: Boolean, actions: HomeActions) {
    val isStacked = LocalDensity.current.fontScale > LARGE_TEXT
    val buttons = @Composable { side: Modifier ->
        HomeButton(R.drawable.ic_send, stringResource(R.string.send_files), 0, isConnected, isStacked, side, actions.sendFiles)
        HomeButton(R.drawable.ic_clipboard, stringResource(R.string.send_clipboard), 1, isConnected, isStacked, side, actions.sendClipboard)
        HomeButton(R.drawable.ic_bell, stringResource(R.string.notifications), 2, true, isStacked, side, actions.notifications)
    }
    if (isStacked) Column(verticalArrangement = Arrangement.spacedBy(4.dp)) { buttons(Modifier.fillMaxWidth()) }
    else Row(Modifier.fillMaxWidth().height(IntrinsicSize.Max), Arrangement.spacedBy(4.dp)) { buttons(Modifier.weight(1f).fillMaxHeight()) }
}

@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun HomeButton(@DrawableRes icon: Int, label: String, place: Int, isOn: Boolean, isStacked: Boolean, modifier: Modifier, act: () -> Unit) {
    val (outer, inner) = CornerSize(28.dp) to CornerSize(8.dp)
    val first = if (place == 0) outer else inner
    val last = if (place == 2) outer else inner
    val shape = if (isStacked) RoundedCornerShape(first, first, last, last) else RoundedCornerShape(first, last, last, first)
    FilledTonalButton(act, ButtonShapes(shape, RoundedCornerShape(16.dp)), modifier, isOn, contentPadding = PaddingValues(8.dp, 20.dp)) {
        val text = @Composable { Text(label, textAlign = TextAlign.Center, style = MaterialTheme.typography.labelLarge) }
        if (isStacked) {
            Icon(painterResource(icon), null, Modifier.padding(end = 12.dp))
            text()
        } else Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Icon(painterResource(icon), null)
            text()
        }
    }
}
