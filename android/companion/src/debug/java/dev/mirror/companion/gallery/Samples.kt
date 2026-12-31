package dev.mirror.companion.gallery

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import dev.mirror.companion.app.FilesPage
import dev.mirror.companion.app.HomeActions
import dev.mirror.companion.app.HomePage
import dev.mirror.companion.app.MirrorApp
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
import dev.mirror.companion.mac.MacSession
import dev.mirror.companion.mac.MacState
import dev.mirror.companion.mac.MovedFile
import dev.mirror.companion.mac.Moving
import dev.mirror.companion.mac.Reach

/** Every screen of the app with invented content. */
object Samples {
    private const val MINUTE = 60_000L
    private const val DAY = 24 * 60 * MINUTE
    private val now = System.currentTimeMillis()
    private const val MAC = "MacBook Air"
    private val connected = MacState(MAC, Reach.CONNECTED, 0, now)
    private val moving = Moving("Holiday film.mp4", false, 640_000_000, 1_500_000_000)

    private val files = listOf(
        MovedFile("1", "Train tickets.pdf", "application/pdf", 240_000, true, true, now - 5 * MINUTE),
        MovedFile("2", "IMG_2041.jpg", "image/jpeg", 3_400_000, false, false, now - 40 * MINUTE),
        MovedFile("3", "A report with a long name that does not fit into one line.docx", "", 98_000, true, true, now - DAY),
        MovedFile("4", "Pictures", "", -1, true, true, now - DAY - 3 * MINUTE),
        MovedFile("5", "voice.m4a", "audio/mp4", 1_200_000, false, false, now - 9 * DAY),
    )
    private val sessions = listOf(MacSession(now - 12 * MINUTE), MacSession(now - DAY, now - DAY + 95 * MINUTE), MacSession(now - 3 * DAY, now - 3 * DAY + 20_000))
    private val apps = listOf("Calendar", "Camera", "Mail", "Messages", "Music", "Photos").mapIndexed { i, name -> NoticeApp(name, name, null, i != 4) }

    private val home = HomeActions({}, {}, {}, {}, {})
    private val security = SecurityActions({}, {}, {}, {}, {})

    /** By the name of the picture. */
    val screens: Map<String, @Composable () -> Unit> = linkedMapOf(
        "setup" to { SetupPage({}, {}) },
        "scan" to { Scan(ScanStep.LOOKING) },
        "scan-no-camera" to { Scan(ScanStep.NO_CAMERA) },
        "scan-waiting" to { Scan(ScanStep.WAITING) },
        "scan-no-answer" to { Scan(ScanStep.NO_ANSWER) },
        "home-in-use" to { App(Place.HOME) { HomePage(connected.copy(sessions = 1), null, it, home, now) } },
        "home-connected" to { App(Place.HOME) { HomePage(connected, moving, it, home, now) } },
        "home-nearby" to { App(Place.HOME) { HomePage(connected.copy(reach = Reach.NEARBY), null, it, home, now) } },
        "home-away" to { App(Place.HOME) { HomePage(connected.copy(reach = Reach.AWAY, lastSeen = now - 3 * 60 * MINUTE), null, it, home, now) } },
        "files" to { App(Place.FILES) { FilesPage(files, moving, {}, {}) } },
        "files-empty" to { App(Place.FILES) { FilesPage(emptyList(), null, {}, {}) } },
        "notifications" to { App(Place.NOTIFICATIONS) { NotificationsPage(true, apps, {}, { _, _ -> }) } },
        "notifications-off" to { App(Place.NOTIFICATIONS) { NotificationsPage(false, emptyList(), {}, { _, _ -> }) } },
        "security" to { App(Place.SECURITY) { SecurityPage(connected.copy(sessions = 1), Networks("Library", true, listOf("Home")), sessions, security) } },
    )

    /** Without the camera. */
    @Composable
    private fun Scan(step: ScanStep) = ScanPage(step, ScanActions({}, {}, {}, {}, {})) { Box(it.background(Color.DarkGray)) }

    @Composable
    private fun App(place: Place, page: @Composable (isWide: Boolean) -> Unit) = MirrorApp(place, {}) { _, isWide -> page(isWide) }
}
