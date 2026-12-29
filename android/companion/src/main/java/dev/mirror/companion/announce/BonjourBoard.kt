package dev.mirror.companion.announce

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.util.Log
import dev.mirror.link.AnnounceChannel

/** Android's own Bonjour. It answers for this process, in every Wi-Fi and hotspot that the phone is in. */
class BonjourBoard(private val context: Context, private val failed: () -> Unit) : Announcement.Board {
    private var shown: NsdManager.RegistrationListener? = null

    override fun show(port: Int) {
        val service = NsdServiceInfo().apply {
            serviceName = AnnounceChannel.SERVICE_NAME
            serviceType = AnnounceChannel.SERVICE_TYPE
            setPort(port)
        }
        val listener = Listener()
        shown = listener
        try {
            manager()?.registerService(service, NsdManager.PROTOCOL_DNS_SD, listener)
        } catch (e: RuntimeException) {
            Log.w(TAG, "Android does not announce Mirror", e)
        }
    }

    override fun takeBack() {
        val listener = shown ?: return
        shown = null
        try {
            manager()?.unregisterService(listener)
        } catch (e: IllegalArgumentException) {
            // Android refused to announce it before, and does not know the listener any more.
            Log.i(TAG, "Nothing to take back", e)
        }
    }

    private fun manager(): NsdManager? = context.getSystemService(NsdManager::class.java)

    private inner class Listener : NsdManager.RegistrationListener {
        override fun onServiceRegistered(service: NsdServiceInfo) {
            Log.i(TAG, "Announced")
        }

        override fun onRegistrationFailed(service: NsdServiceInfo, error: Int) {
            Log.w(TAG, "Android does not announce Mirror: error $error")
            if (shown === this) failed()
        }

        override fun onServiceUnregistered(service: NsdServiceInfo) {}
        override fun onUnregistrationFailed(service: NsdServiceInfo, error: Int) {
            Log.w(TAG, "The announcement stays until this app ends: error $error")
        }
    }

    private companion object {
        const val TAG = "MirrorAnnounce"
    }
}
