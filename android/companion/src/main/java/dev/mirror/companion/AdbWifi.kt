package dev.mirror.companion

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.wifi.WifiManager
import android.provider.Settings

/**
 * Android's Wireless debugging switch is the global setting `adb_wifi_enabled`
 * (`Settings.Global.ADB_WIFI_ENABLED`, hidden from the SDK). `AdbService` watches it and
 * starts adbd's TLS listener, which advertises `_adb-tls-connect._tcp` over mDNS. The Mac
 * already looks for that service when its saved address fails.
 *
 * Android sets it back to 0 at boot and whenever Wi-Fi drops. It only starts the listener
 * while the phone has joined a Wi-Fi network: with the phone sharing mobile data over its
 * own hotspot, the setting can read 1 and still nothing listens (`dumpsys adb` shows
 * `tls_port=0`). The Mac reaches a hotspot phone through `adb tcpip` over USB instead.
 */
object AdbWifi {
    private const val SETTING = "adb_wifi_enabled"

    fun canWrite(context: Context): Boolean =
        context.checkSelfPermission(Manifest.permission.WRITE_SECURE_SETTINGS) ==
            PackageManager.PERMISSION_GRANTED

    fun canReadNetworkName(context: Context): Boolean =
        context.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED

    fun isOn(context: Context): Boolean =
        Settings.Global.getInt(context.contentResolver, SETTING, 0) == 1

    /**
     * True when the phone has joined a Wi-Fi network as a client. Android 16 and later also
     * list the phone's own hotspot as a TRANSPORT_WIFI network (`ap_br_wlan2` on a Pixel),
     * marked LOCAL_NETWORK, so that one is skipped.
     */
    fun onWifiNetwork(context: Context): Boolean {
        val connectivity = context.getSystemService(ConnectivityManager::class.java) ?: return false
        @Suppress("DEPRECATION") // allNetworks: a one-shot read, no callback needed.
        return connectivity.allNetworks.any { network ->
            val caps = connectivity.getNetworkCapabilities(network) ?: return@any false
            caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) && !caps.hasCapability(LOCAL_NETWORK)
        }
    }

    /** `NetworkCapabilities.NET_CAPABILITY_LOCAL_NETWORK` (API 35); older phones never set it. */
    private const val LOCAL_NETWORK = 36

    /** Returns false when the Mac has not granted WRITE_SECURE_SETTINGS. */
    fun set(context: Context, on: Boolean): Boolean {
        if (!canWrite(context)) return false
        return try {
            Settings.Global.putInt(context.contentResolver, SETTING, if (on) 1 else 0)
        } catch (e: SecurityException) {
            false
        }
    }

    /** The raw `WifiInfo.getSSID()` value; see [NetworkApproval.normalize]. */
    @Suppress("DEPRECATION") // The callback form needs a live process; this is a one-shot read.
    fun currentRawSsid(context: Context): String? {
        val wifi = context.getSystemService(WifiManager::class.java) ?: return null
        return wifi.connectionInfo?.ssid
    }

    fun currentSsid(context: Context): String? = NetworkApproval.normalize(currentRawSsid(context))
}
