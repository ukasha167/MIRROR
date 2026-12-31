package dev.mirror.companion.app

import android.text.format.DateUtils
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import dev.mirror.companion.R
import dev.mirror.companion.mac.MacSession
import dev.mirror.companion.mac.MacState
import dev.mirror.companion.mac.Reach

/** The Wi-Fi of now, and where the Mac may come back by itself after the phone was restarted. */
data class Networks(val current: String?, val isOnWifi: Boolean, val approved: List<String>)

class SecurityActions(val disconnect: () -> Unit, val forget: () -> Unit, val approve: (String) -> Unit, val removeNetwork: (String) -> Unit, val clearHistory: () -> Unit)

/** Null when no Mac is paired. */
@Composable
fun SecurityPage(mac: MacState?, networks: Networks, sessions: List<MacSession>, actions: SecurityActions) {
    var asks by rememberSaveable { mutableStateOf(false) }
    if (asks) ForgetDialog({ asks = false }) {
        asks = false
        actions.forget()
    }
    val context = LocalContext.current
    Page(stringResource(R.string.security)) {
        item("mac") {
            SectionTitle(stringResource(R.string.paired_mac))
            if (mac == null) return@item GroupRow(stringResource(R.string.no_mac), 0, 1, text = stringResource(R.string.no_mac_text))
            GroupRow(mac.name ?: stringResource(R.string.the_mac), 0, 1, text = stringResource(mac.reach.title),
                leading = { Icon(painterResource(R.drawable.ic_laptop), null) })
            Row(Modifier.fillMaxWidth().padding(top = 8.dp), Arrangement.spacedBy(8.dp)) {
                FilledTonalButton(actions.disconnect, Modifier.weight(1f), mac.sessions > 0) { Text(stringResource(R.string.disconnect)) }
                OutlinedButton({ asks = true }, Modifier.weight(1f), mac.reach == Reach.CONNECTED) { Text(stringResource(R.string.forget)) }
            }
            if (mac.reach != Reach.CONNECTED) Hint(stringResource(R.string.forget_needs_mac))
        }
        item("networks") {
            SectionTitle(stringResource(R.string.networks))
            Hint(stringResource(R.string.networks_text))
            val new = networks.current?.takeIf { it !in networks.approved }
            if (new != null) Button({ actions.approve(new) }, Modifier.fillMaxWidth().padding(vertical = 8.dp)) { Text(stringResource(R.string.allow_network, new)) }
            else if (networks.approved.isEmpty()) Hint(stringResource(if (networks.isOnWifi) R.string.network_hidden else R.string.network_none))
        }
        itemsIndexed(networks.approved, { _, name -> "network $name" }) { index, name ->
            GroupRow(name, index, networks.approved.size, leading = { Icon(painterResource(R.drawable.ic_wifi), null) },
                trailing = { TextButton({ actions.removeNetwork(name) }) { Text(stringResource(R.string.remove)) } })
        }
        item("sessions") {
            SectionTitle(stringResource(R.string.session_history))
            if (sessions.isEmpty()) Hint(stringResource(R.string.session_history_empty))
        }
        itemsIndexed(sessions, { _, session -> session.start }) { index, session ->
            val start = DateUtils.formatDateTime(context, session.start, DateUtils.FORMAT_SHOW_DATE or DateUtils.FORMAT_SHOW_TIME or DateUtils.FORMAT_ABBREV_ALL)
            GroupRow(start, index, sessions.size, text = if (session.end == 0L) stringResource(R.string.session_now) else length(session.end - session.start))
        }
        if (sessions.any { it.end != 0L }) item("clear") {
            TextButton(actions.clearHistory, Modifier.padding(top = 8.dp)) { Text(stringResource(R.string.clear_history)) }
        }
    }
}

@Composable
private fun length(ms: Long): String {
    val minutes = (ms / 60_000).toInt()
    return when {
        minutes < 1 -> stringResource(R.string.under_a_minute)
        minutes < 60 -> stringResource(R.string.minutes, minutes)
        else -> stringResource(R.string.hours_minutes, minutes / 60, minutes % 60)
    }
}

@Composable
private fun Hint(text: String) = Text(text, Modifier.padding(horizontal = 16.dp, vertical = 4.dp),
    style = androidx.compose.material3.MaterialTheme.typography.bodyMedium, color = androidx.compose.material3.MaterialTheme.colorScheme.onSurfaceVariant)

@Composable
private fun ForgetDialog(cancel: () -> Unit, forget: () -> Unit) = AlertDialog(
    cancel, { TextButton(forget) { Text(stringResource(R.string.forget)) } }, dismissButton = { TextButton(cancel) { Text(stringResource(R.string.cancel)) } },
    title = { Text(stringResource(R.string.forget_title)) }, text = { Text(stringResource(R.string.forget_text)) },
)
