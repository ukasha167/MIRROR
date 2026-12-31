package dev.mirror.companion.mac

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.core.content.IntentCompat
import androidx.lifecycle.lifecycleScope
import dev.mirror.companion.R
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

/**
 * The share sheet's way to the Mac. It shows nothing but a short message. It goes behind the other apps and stays until
 * the Mac has the files, because Android lets this app read them only as long as this activity lives.
 */
class SendActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Android made it again after it had ended the process. The right to read the files is gone.
        if (savedInstanceState != null) return finishAndRemoveTask()
        val files = files(intent)
        val text = intent.getStringExtra(Intent.EXTRA_TEXT).orEmpty()
        MacLink.look()
        lifecycleScope.launch {
            val name = MacLink.mac.value.name ?: getString(R.string.the_mac)
            withTimeoutOrNull(ANSWER_MS) { MacLink.mac.first { it.reach == Reach.CONNECTED } }
            val before = MacLink.files.value
            val isTaken = (files.isNotEmpty() || text.isNotEmpty()) && withContext(Dispatchers.IO) { MacLink.give(text, files) }
            Toast.makeText(applicationContext, getString(if (isTaken) R.string.sending_to else R.string.not_connected_to, name), Toast.LENGTH_SHORT).show()
            if (!isTaken || files.isEmpty()) return@launch finishAndRemoveTask()
            moveTaskToBack(true)
            withTimeoutOrNull(LONGEST_MS) { MacLink.files.first { now -> now.count { !it.toPhone && it !in before } >= files.size } }
            // The last answer to the Mac is on its way.
            delay(1_000)
            finishAndRemoveTask()
        }
    }

    private fun files(intent: Intent): List<Uri> {
        val all = if (intent.action == Intent.ACTION_SEND_MULTIPLE) {
            IntentCompat.getParcelableArrayListExtra(intent, Intent.EXTRA_STREAM, Uri::class.java).orEmpty()
        } else listOfNotNull(IntentCompat.getParcelableExtra(intent, Intent.EXTRA_STREAM, Uri::class.java))
        // Another app chose the address. With "file:" it could name a private file of this app.
        return all.filter { it.scheme == "content" && it.authority?.startsWith("dev.mirror.companion") != true }
    }

    private companion object {
        const val ANSWER_MS = 3_000L
        const val LONGEST_MS = 60 * 60_000L
    }
}
