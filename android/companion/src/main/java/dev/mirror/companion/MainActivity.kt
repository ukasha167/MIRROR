package dev.mirror.companion

import android.Manifest
import android.app.KeyguardManager
import android.app.NotificationManager
import android.content.ClipboardManager
import android.content.ComponentName
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.SnackbarResult
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.lifecycleScope
import dev.mirror.companion.app.FilesPage
import dev.mirror.companion.app.HomeActions
import dev.mirror.companion.app.HomePage
import dev.mirror.companion.app.MirrorApp
import dev.mirror.companion.app.MirrorTheme
import dev.mirror.companion.app.Networks
import dev.mirror.companion.app.NoticeApp
import dev.mirror.companion.app.NotificationsPage
import dev.mirror.companion.app.Place
import dev.mirror.companion.app.ScanActions
import dev.mirror.companion.app.ScanPage
import dev.mirror.companion.app.ScanStep
import dev.mirror.companion.app.SecurityActions
import dev.mirror.companion.app.SecurityPage
import dev.mirror.companion.app.SetupPage
import dev.mirror.companion.app.noticeApps
import dev.mirror.companion.continuity.MirrorNotificationService
import dev.mirror.companion.continuity.NotificationChoice
import dev.mirror.companion.mac.MacLink
import dev.mirror.companion.mac.MovedFile
import dev.mirror.companion.mac.Reach
import dev.mirror.companion.scan.ScanBoard
import dev.mirror.companion.scan.ScannedCode
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** The app that the user opens. The screens are in `app`, and what they show comes from [MacLink]. */
class MainActivity : ComponentActivity() {
    private val messages = SnackbarHostState()
    private val choice by lazy { NotificationChoice(this) }
    /** Android tells nobody about these, so each return to the app reads them again. */
    private var networks by mutableStateOf(Networks(null, false, emptyList()))
    private var mayReadNotices by mutableStateOf(false)
    private var hasPermission by mutableStateOf(false)
    private var apps by mutableStateOf<List<NoticeApp>>(emptyList())

    private val pick = registerForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { files ->
        // So that "Send again" works next week too.
        files.forEach { runCatching { contentResolver.takePersistableUriPermission(it, Intent.FLAG_GRANT_READ_URI_PERMISSION) } }
        if (files.isNotEmpty()) give("", files)
    }
    private val askLocalNetwork = registerForActivityResult(ActivityResultContracts.RequestPermission()) {}
    /** Null: the user does not scan. */
    private var scan by mutableStateOf<ScanStep?>(null)
    private val askCamera = registerForActivityResult(ActivityResultContracts.RequestPermission()) {
        if (scan != null) scan = if (it) ScanStep.LOOKING else ScanStep.NO_CAMERA
    }
    private var scanLimit: Job? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        setContent { MirrorTheme { Content() } }
        // Without it Android 17 announces the phone in no network. The Mac grants it at the set-up of a new phone.
        if (savedInstanceState == null && Build.VERSION.SDK_INT >= 37 && AdbWifi.canWrite(this) &&
            checkSelfPermission(LOCAL_NETWORK) != android.content.pm.PackageManager.PERMISSION_GRANTED) askLocalNetwork.launch(LOCAL_NETWORK)
    }

    override fun onResume() {
        super.onResume()
        MacLink.look()
        // Allowed in Android's settings meanwhile.
        if (scan == ScanStep.NO_CAMERA && mayUse(Manifest.permission.CAMERA)) scan = ScanStep.LOOKING
        if (AdbWifi.canWrite(this)) WifiWatch.register(this)
        reload()
    }

    private fun reload() {
        hasPermission = AdbWifi.canWrite(this)
        networks = Networks(AdbWifi.currentSsid(this), AdbWifi.onWifiNetwork(this), ApprovedNetworks(this).all().toList())
        mayReadNotices = getSystemService(NotificationManager::class.java).isNotificationListenerAccessGranted(LISTENER)
        lifecycleScope.launch { apps = withContext(Dispatchers.IO) { noticeApps(this@MainActivity, choice.hidden()) } }
    }

    @Composable
    private fun Content() {
        val mac by MacLink.mac.collectAsStateWithLifecycle()
        val moving by MacLink.moving.collectAsStateWithLifecycle()
        val files by MacLink.files.collectAsStateWithLifecycle()
        val sessions by MacLink.sessions.collectAsStateWithLifecycle()
        val isForgotten by MacLink.isForgotten.collectAsStateWithLifecycle()
        var place by rememberSaveable { mutableStateOf(Place.HOME) }
        LaunchedEffect(mac.reach, scan) { if (mac.reach == Reach.CONNECTED && scan == ScanStep.WAITING) endScan() }
        scan?.let { return ScanPage(it, ScanActions(::scanned, ::allowCamera, ::startScan, ::openDeveloperOptions, ::endScan)) }
        // A phone from before 0.2 is paired and has no name for the Mac yet.
        if (isForgotten || mac.name == null && !hasPermission) return SetupPage(::startScan, ::openDeveloperOptions)
        MirrorApp(place, { place = it }) { shown, isWide ->
            when (shown) {
                Place.HOME -> HomePage(mac, moving, isWide, HomeActions({ pick.launch(arrayOf("*/*")) }, ::giveClipboard,
                    { place = Place.NOTIFICATIONS }, MacLink::disconnect, ::startScan)) { SnackbarHost(messages) }
                Place.FILES -> FilesPage(files, moving, ::giveAgain, ::remove) { SnackbarHost(messages) }
                Place.NOTIFICATIONS -> NotificationsPage(mayReadNotices, apps, ::openNoticeSettings) { app, isOn ->
                    choice.set(app.id, isOn)
                    apps = apps.map { if (it.id == app.id) it.copy(goesToMac = isOn) else it }
                }
                Place.SECURITY -> SecurityPage(mac, networks, sessions, SecurityActions(MacLink::disconnect, MacLink::forget,
                    { ApprovedNetworks(this).add(it); WifiWatch.register(this); AdbWifi.set(this, true); reload() },
                    { ApprovedNetworks(this).remove(it); reload() }, MacLink::clearSessions))
            }
        }
    }

    // The Mac's code

    private fun mayUse(permission: String) = checkSelfPermission(permission) == android.content.pm.PackageManager.PERMISSION_GRANTED

    private fun startScan() {
        ScanBoard.end(this)
        scan = if (mayUse(Manifest.permission.CAMERA)) ScanStep.LOOKING else ScanStep.NO_CAMERA
        if (scan == ScanStep.NO_CAMERA) askCamera.launch(Manifest.permission.CAMERA)
    }

    /** After two refusals Android does not ask any more, and only its settings can allow it. */
    private fun allowCamera() {
        if (shouldShowRequestPermissionRationale(Manifest.permission.CAMERA)) askCamera.launch(Manifest.permission.CAMERA)
        else open(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", packageName, null)), Settings.ACTION_SETTINGS)
    }

    private fun scanned(code: ScannedCode) {
        scan = ScanStep.WAITING
        ScanBoard.show(this, code)
        scanLimit?.cancel()
        scanLimit = lifecycleScope.launch {
            delay(SCAN_LIMIT_MS)
            ScanBoard.end(this@MainActivity)
            if (scan == ScanStep.WAITING) scan = ScanStep.NO_ANSWER
        }
    }

    private fun endScan() {
        scanLimit?.cancel()
        ScanBoard.end(this)
        scan = null
    }

    override fun onDestroy() {
        ScanBoard.end(this)
        super.onDestroy()
    }

    // What the user gives

    private fun giveClipboard() {
        // Android gives nobody the clipboard of a locked phone, and calls it empty.
        if (getSystemService(KeyguardManager::class.java).isDeviceLocked) return say(getString(R.string.clipboard_locked))
        val clip = getSystemService(ClipboardManager::class.java).primaryClip
        val items = List(clip?.itemCount ?: 0) { clip!!.getItemAt(it) }
        val files = items.mapNotNull { it.uri }.filter { it.scheme == "content" }
        val text = items.mapNotNull { it.text?.toString() }.joinToString("\n")
        if (files.isEmpty() && text.isEmpty()) return say(getString(R.string.clipboard_empty))
        give(text, files)
    }

    private fun give(text: String, files: List<Uri>) = answer { MacLink.give(text, files) }

    private fun giveAgain(file: MovedFile) = answer { MacLink.giveAgain(file) }

    private fun answer(give: () -> Boolean) {
        val name = MacLink.mac.value.name ?: getString(R.string.the_mac)
        lifecycleScope.launch {
            val isTaken = withContext(Dispatchers.IO) { give() }
            messages.showSnackbar(getString(if (isTaken) R.string.sending_to else R.string.not_sent_to, name))
        }
    }

    private fun remove(file: MovedFile) {
        MacLink.remove(file)
        lifecycleScope.launch {
            if (messages.showSnackbar(getString(R.string.removed_from_list), getString(R.string.undo)) == SnackbarResult.ActionPerformed) MacLink.putBack(file)
        }
    }

    private fun say(text: String) {
        lifecycleScope.launch { messages.showSnackbar(text) }
    }

    // Android's settings

    private fun openNoticeSettings() = open(Intent(Settings.ACTION_NOTIFICATION_LISTENER_DETAIL_SETTINGS)
        .putExtra(Settings.EXTRA_NOTIFICATION_LISTENER_COMPONENT_NAME, LISTENER.flattenToString()), Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)

    private fun openDeveloperOptions() = open(Intent(Settings.ACTION_APPLICATION_DEVELOPMENT_SETTINGS), Settings.ACTION_DEVICE_INFO_SETTINGS)

    /** Developer options stay hidden until the user has turned them on, and some phones have no page for one app. */
    private fun open(page: Intent, instead: String) {
        runCatching { startActivity(page) }.recoverCatching { startActivity(Intent(instead)) }
    }

    private companion object {
        /** The Mac looks for the phone for 30 s, and then puts its program on it. */
        const val SCAN_LIMIT_MS = 60_000L
        const val LOCAL_NETWORK = Manifest.permission.ACCESS_LOCAL_NETWORK
        val LISTENER = ComponentName("dev.mirror.companion", MirrorNotificationService::class.java.name)
    }
}
