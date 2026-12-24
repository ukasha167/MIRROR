package dev.mirror.companion.home

import android.app.AppOpsManager
import android.app.usage.UsageStatsManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Process
import android.provider.MediaStore
import android.provider.Telephony
import android.telecom.TelecomManager
import java.util.concurrent.TimeUnit

/** Reads the last 30 days of use if the user or the Mac has allowed it. Never asks for access. */
class SystemAppUsage(private val context: Context) : AppUsage {
    override fun packagesByUse(): List<String>? {
        val ops = context.getSystemService(AppOpsManager::class.java)
        val mode = ops.unsafeCheckOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), context.packageName)
        if (mode != AppOpsManager.MODE_ALLOWED) return null
        val now = System.currentTimeMillis()
        return context.getSystemService(UsageStatsManager::class.java)
            .queryAndAggregateUsageStats(now - TimeUnit.DAYS.toMillis(30), now)
            .values
            .filter { it.totalTimeInForeground > 0 && it.packageName != context.packageName }
            .sortedByDescending { it.totalTimeInForeground }
            .map { it.packageName }
            .ifEmpty { null }
    }
}

/** The user's own phone, messages, browser and camera apps, for the dock on the first run. */
fun usualPackages(context: Context): List<String> {
    fun default(intent: Intent) =
        context.packageManager.resolveActivity(intent, 0)?.activityInfo?.packageName
    return listOfNotNull(
        context.getSystemService(TelecomManager::class.java)?.defaultDialerPackage,
        Telephony.Sms.getDefaultSmsPackage(context),
        default(Intent(Intent.ACTION_VIEW, Uri.parse("https://example.com")).addCategory(Intent.CATEGORY_BROWSABLE)),
        default(Intent(MediaStore.INTENT_ACTION_STILL_IMAGE_CAMERA)),
    )
}
