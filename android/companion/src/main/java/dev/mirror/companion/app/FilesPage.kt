package dev.mirror.companion.app

import android.text.format.DateUtils
import android.text.format.Formatter
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearWavyProgressIndicator
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SwipeToDismissBox
import androidx.compose.material3.SwipeToDismissBoxValue
import androidx.compose.material3.Text
import androidx.compose.material3.rememberSwipeToDismissBoxState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import dev.mirror.companion.R
import dev.mirror.companion.mac.MovedFile
import dev.mirror.companion.mac.Moving
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import kotlinx.coroutines.launch

/** The files in their order, one list for each day. */
fun byDay(files: List<MovedFile>, zone: ZoneId): List<Pair<LocalDate, List<MovedFile>>> =
    files.sortedByDescending { it.at }.groupBy { Instant.ofEpochMilli(it.at).atZone(zone).toLocalDate() }.toList()

@Composable
fun FilesPage(files: List<MovedFile>, moving: Moving?, again: (MovedFile) -> Unit, remove: (MovedFile) -> Unit,
    today: LocalDate = LocalDate.now(), snackbar: @Composable () -> Unit = {}) {
    val days = byDay(files, ZoneId.systemDefault())
    Page(stringResource(R.string.files), snackbar) {
        moving?.let { item("moving") { MovingCard(it) } }
        if (files.isEmpty() && moving == null) item("empty") {
            EmptyPage(R.drawable.ic_folder, stringResource(R.string.files_empty), stringResource(R.string.files_empty_text))
        }
        days.forEach { (day, group) ->
            item(day.toString()) { SectionTitle(dayName(day, today)) }
            itemsIndexed(group, { _, file -> file.id }) { index, file ->
                Box(Modifier.animateItem()) { FileRow(file, index, group.size, { again(file) }, { remove(file) }) }
            }
        }
    }
}

@Composable
private fun dayName(day: LocalDate, today: LocalDate): String = when (day) {
    today -> stringResource(R.string.today)
    today.minusDays(1) -> stringResource(R.string.yesterday)
    else -> day.format(DateTimeFormatter.ofLocalizedDate(FormatStyle.LONG).withLocale(LocalContext.current.resources.configuration.locales[0]))
}

/** A swipe towards the end sends the file again, one towards the start takes it from the list. The file itself stays. */
@Composable
private fun FileRow(file: MovedFile, index: Int, count: Int, again: () -> Unit, remove: () -> Unit) {
    val context = LocalContext.current
    val state = rememberSwipeToDismissBoxState()
    val scope = rememberCoroutineScope()
    val (sendWord, removeWord) = stringResource(R.string.send_again) to stringResource(R.string.remove_from_list)
    SwipeToDismissBox(state, { SwipeBack(state.dismissDirection) }, Modifier.clip(groupShape(index, count)).semantics {
        customActions = listOf(CustomAccessibilityAction(sendWord) { again(); true }, CustomAccessibilityAction(removeWord) { remove(); true })
    }, onDismiss = {
        if (it == SwipeToDismissBoxValue.StartToEnd) {
            again()
            scope.launch { state.reset() }
        } else remove()
    }) {
        val time = DateUtils.formatDateTime(context, file.at, DateUtils.FORMAT_SHOW_TIME)
        val way = stringResource(if (file.toPhone) R.string.from_mac else R.string.to_mac)
        val size = if (file.size >= 0) Formatter.formatShortFileSize(context, file.size) else null
        GroupRow(file.name, index, count, text = listOfNotNull(way, size, time).joinToString(" · "),
            leading = { Icon(painterResource(if (file.toPhone) R.drawable.ic_down else R.drawable.ic_up), null) })
    }
}

@Composable
private fun SwipeBack(way: SwipeToDismissBoxValue) {
    val colors = MaterialTheme.colorScheme
    val isAgain = way == SwipeToDismissBoxValue.StartToEnd
    if (way == SwipeToDismissBoxValue.Settled) return
    Box(Modifier.fillMaxSize().background(if (isAgain) colors.primaryContainer else colors.errorContainer).padding(horizontal = 24.dp),
        if (isAgain) Alignment.CenterStart else Alignment.CenterEnd) {
        Icon(painterResource(if (isAgain) R.drawable.ic_again else R.drawable.ic_delete), null,
            tint = if (isAgain) colors.onPrimaryContainer else colors.onErrorContainer)
    }
}

@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun MovingCard(moving: Moving) = Card(
    Modifier.fillMaxWidth(), RoundedCornerShape(28.dp), CardDefaults.cardColors(MaterialTheme.colorScheme.tertiaryContainer),
) {
    val context = LocalContext.current
    Column(Modifier.padding(20.dp), Arrangement.spacedBy(12.dp)) {
        Text(moving.title, style = MaterialTheme.typography.titleMedium, maxLines = 1, overflow = TextOverflow.Ellipsis)
        LinearWavyProgressIndicator({ moving.part }, Modifier.fillMaxWidth(), LocalContentColor.current, LocalContentColor.current.copy(alpha = 0.3f))
        Text(stringResource(if (moving.toPhone) R.string.files_to_phone else R.string.files_to_mac,
            Formatter.formatShortFileSize(context, moving.done), Formatter.formatShortFileSize(context, moving.total)),
            style = MaterialTheme.typography.bodyMedium)
    }
}
