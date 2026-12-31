package dev.mirror.companion.scan

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.SystemClock
import android.util.Log
import dev.mirror.companion.AdbWifi

/**
 * Tells the Mac that this phone read its code. A Mac that the phone still trusts then connects by itself, asks
 * [password] and pairs. `ScanBrowser.swift` looks for the announcement.
 */
object ScanBoard {
    /** `ScanBrowser.swift` has the same name. */
    private const val SERVICE_TYPE = "_mirror-scan._tcp"
    /** Android wants a port. Nothing listens there. */
    private const val NO_PORT = 9
    private const val TAG = "MirrorScan"

    private val keeper = CodeKeeper(SystemClock::elapsedRealtime)
    private var shown: NsdManager.RegistrationListener? = null

    /** On the main thread, as [end]. */
    fun show(context: Context, code: ScannedCode) {
        end(context)
        keeper.keep(code)
        // The user has the Mac in front of them. Android asks once more in a Wi-Fi that it does not know.
        AdbWifi.set(context, true)
        val service = NsdServiceInfo().apply {
            serviceName = code.name
            serviceType = SERVICE_TYPE
            setPort(NO_PORT)
        }
        val listener = Listener()
        try {
            manager(context)?.registerService(service, NsdManager.PROTOCOL_DNS_SD, listener)
            shown = listener
        } catch (e: RuntimeException) {
            Log.w(TAG, "Android does not announce the scan", e)
        }
    }

    fun end(context: Context) {
        keeper.forget()
        val listener = shown ?: return
        shown = null
        try {
            manager(context)?.unregisterService(listener)
        } catch (e: IllegalArgumentException) {
            Log.i(TAG, "Nothing to take back", e)
        }
    }

    fun password(name: String?): String? = keeper.password(name)

    private fun manager(context: Context) = context.applicationContext.getSystemService(NsdManager::class.java)

    private class Listener : NsdManager.RegistrationListener {
        override fun onServiceRegistered(service: NsdServiceInfo) { Log.i(TAG, "Announced") }
        override fun onRegistrationFailed(service: NsdServiceInfo, error: Int) { Log.w(TAG, "Android does not announce the scan: error $error") }
        override fun onServiceUnregistered(service: NsdServiceInfo) {}
        override fun onUnregistrationFailed(service: NsdServiceInfo, error: Int) { Log.w(TAG, "The announcement stays until this app ends: error $error") }
    }
}
