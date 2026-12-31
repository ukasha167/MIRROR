package dev.mirror.companion.app

import androidx.annotation.DrawableRes
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.Icon
import androidx.compose.material3.LargeFlexibleTopAppBar
import androidx.compose.material3.ListItem
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.material3.rememberTopAppBarState
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp

/** Lines get too long to read on a tablet, so nothing grows wider than this. */
internal val PAGE_WIDTH = 640.dp

/** A page with a large title that shrinks when its list scrolls. */
@OptIn(ExperimentalMaterial3Api::class, ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun Page(title: String, snackbar: @Composable () -> Unit = {}, content: LazyListScope.() -> Unit) {
    val scroll = TopAppBarDefaults.exitUntilCollapsedScrollBehavior(rememberTopAppBarState())
    Scaffold(
        Modifier.nestedScroll(scroll.nestedScrollConnection),
        topBar = {
            // As wide as the list below it.
            Box(Modifier.fillMaxWidth(), Alignment.Center) {
                LargeFlexibleTopAppBar({ Text(title) }, Modifier.widthIn(max = PAGE_WIDTH), scrollBehavior = scroll,
                    colors = TopAppBarDefaults.topAppBarColors(scrolledContainerColor = MaterialTheme.colorScheme.surface))
            }
        },
        snackbarHost = snackbar,
    ) { room ->
        Box(Modifier.fillMaxSize().padding(room), Alignment.TopCenter) {
            LazyColumn(Modifier.widthIn(max = PAGE_WIDTH).fillMaxSize(), contentPadding = PaddingValues(16.dp, 0.dp, 16.dp, 24.dp),
                verticalArrangement = Arrangement.spacedBy(2.dp), content = content)
        }
    }
}

@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun SectionTitle(text: String) = Text(text, Modifier.padding(start = 16.dp, top = 20.dp, bottom = 8.dp).semantics { heading() },
    style = MaterialTheme.typography.titleSmallEmphasized, color = MaterialTheme.colorScheme.primary)

/** Rows of one group touch each other, and only the outer corners are large. */
fun groupShape(index: Int, count: Int): Shape {
    val (large, small) = 20.dp to 4.dp
    val top = if (index == 0) large else small
    val bottom = if (index == count - 1) large else small
    return RoundedCornerShape(top, top, bottom, bottom)
}

@Composable
fun GroupRow(
    title: String, index: Int, count: Int, modifier: Modifier = Modifier, text: String? = null,
    leading: (@Composable () -> Unit)? = null, trailing: (@Composable () -> Unit)? = null,
) = ListItem(
    modifier.fillMaxWidth().clip(groupShape(index, count)),
    supportingContent = text?.let { { Text(it) } }, leadingContent = leading, trailingContent = trailing,
    colors = ListItemDefaults.colors(containerColor = MaterialTheme.colorScheme.surfaceContainer),
) { Text(title) }

/** A picture, one sentence and at most one button, where a list has nothing to show. */
@Composable
fun EmptyPage(@DrawableRes icon: Int, title: String, text: String, action: (@Composable () -> Unit)? = null) = Column(
    Modifier.fillMaxWidth().padding(24.dp, 48.dp), Arrangement.spacedBy(12.dp), Alignment.CenterHorizontally,
) {
    Surface(Modifier.size(96.dp), RoundedCornerShape(32.dp), MaterialTheme.colorScheme.secondaryContainer) {
        Box(contentAlignment = Alignment.Center) { Icon(painterResource(icon), null, Modifier.size(40.dp)) }
    }
    Text(title, style = MaterialTheme.typography.headlineSmall, textAlign = TextAlign.Center)
    Text(text, style = MaterialTheme.typography.bodyLarge, textAlign = TextAlign.Center,
        color = MaterialTheme.colorScheme.onSurfaceVariant)
    action?.invoke()
}
