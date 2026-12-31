package dev.mirror.companion.app

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.MaterialShapes
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.toShape
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import dev.mirror.companion.R

/** Before the first Mac, and after the last one was forgotten. The Mac does the pairing itself. */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun SetupPage(scan: () -> Unit, openSettings: () -> Unit) = Scaffold { room ->
    Box(Modifier.fillMaxSize().padding(room).verticalScroll(rememberScrollState()), Alignment.Center) {
        Column(Modifier.widthIn(max = PAGE_WIDTH).padding(24.dp, 32.dp), Arrangement.spacedBy(24.dp)) {
            Text(stringResource(R.string.setup_title), Modifier.semantics { heading() }, style = MaterialTheme.typography.displaySmallEmphasized)
            Text(stringResource(R.string.setup_text), style = MaterialTheme.typography.bodyLarge, color = MaterialTheme.colorScheme.onSurfaceVariant)
            listOf(R.string.setup_step_1, R.string.setup_step_2, R.string.setup_step_3).forEachIndexed { index, step ->
                Step(index + 1, stringResource(step))
            }
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Button(scan) { Text(stringResource(R.string.scan_button)) }
                OutlinedButton(openSettings) { Text(stringResource(R.string.open_developer_options)) }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun Step(number: Int, text: String) = Row(
    horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically,
) {
    Surface(Modifier.size(48.dp), MaterialShapes.Cookie9Sided.toShape(), MaterialTheme.colorScheme.primaryContainer) {
        Box(contentAlignment = Alignment.Center) { Text("$number", style = MaterialTheme.typography.titleMedium) }
    }
    Text(text, Modifier.weight(1f), style = MaterialTheme.typography.bodyLarge)
}
