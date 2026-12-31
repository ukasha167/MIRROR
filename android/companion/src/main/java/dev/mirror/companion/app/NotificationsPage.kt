package dev.mirror.companion.app

import android.content.Context
import android.content.Intent
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.selection.toggleable
import androidx.compose.material3.Button
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import androidx.core.graphics.drawable.toBitmap
import dev.mirror.companion.R

/** An app that may show notifications. */
data class NoticeApp(val id: String, val name: String, val icon: ImageBitmap?, val goesToMac: Boolean)

/** The apps that a launcher shows, by name. Takes a moment, so not on the main thread. */
fun noticeApps(context: Context, hidden: Set<String>): List<NoticeApp> {
    val packages = context.packageManager
    val side = (40 * context.resources.displayMetrics.density).toInt()
    return packages.queryIntentActivities(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER), 0)
        .map { it.activityInfo }.distinctBy { it.packageName }.filter { it.packageName != context.packageName }
        .map { NoticeApp(it.packageName, it.applicationInfo.loadLabel(packages).toString(),
            runCatching { it.applicationInfo.loadIcon(packages).toBitmap(side, side).asImageBitmap() }.getOrNull(), it.packageName !in hidden) }
        .sortedWith(compareBy(String.CASE_INSENSITIVE_ORDER) { it.name })
}

/** `isAllowed`: Android lets Mirror read notifications. */
@Composable
fun NotificationsPage(isAllowed: Boolean, apps: List<NoticeApp>, allow: () -> Unit, set: (NoticeApp, Boolean) -> Unit) = Page(stringResource(R.string.notifications)) {
    if (!isAllowed) return@Page item("ask") {
        EmptyPage(R.drawable.ic_bell, stringResource(R.string.notices_off), stringResource(R.string.notices_off_text)) {
            Button(allow) { Text(stringResource(R.string.open_settings)) }
        }
    }
    item("title") { SectionTitle(stringResource(R.string.notices_show)) }
    itemsIndexed(apps, { _, app -> app.id }) { index, app ->
        GroupRow(app.name, index, apps.size, Modifier.toggleable(app.goesToMac, role = Role.Switch) { set(app, it) },
            leading = app.icon?.let { { Image(it, null, Modifier.size(40.dp)) } },
            trailing = { Switch(app.goesToMac, null) })
    }
}
