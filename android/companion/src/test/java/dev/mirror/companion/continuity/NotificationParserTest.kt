package dev.mirror.companion.continuity

import dev.mirror.link.LinkMessages.CallAction
import dev.mirror.link.LinkMessages.NotificationKind
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class NotificationParserTest {

    @Test
    fun classifiesCallsLiveUpdatesAndAlerts() {
        assertEquals(
            NotificationKind.CALL,
            NotificationParser.classify("call", null, true, false, false, NotificationParser.NO_PROGRESS, null, hasFullScreen = true)
        )
        assertEquals(
            NotificationKind.CALL,
            NotificationParser.classify("msg", "android.app.Notification\$CallStyle", true, false, false, NotificationParser.NO_PROGRESS, null, NotificationParser.CALL_INCOMING)
        )
        assertEquals(
            NotificationKind.LIVE_UPDATE,
            NotificationParser.classify("status", null, true, true, false, NotificationParser.NO_PROGRESS, null)
        )
        assertEquals(
            NotificationKind.LIVE_UPDATE,
            NotificationParser.classify("transport", null, true, false, false, 45, "4 min")
        )
        assertEquals(
            NotificationKind.LIVE_UPDATE,
            NotificationParser.classify("alarm", null, true, false, true, NotificationParser.NO_PROGRESS, null)
        )
        assertEquals(
            NotificationKind.ALERT,
            NotificationParser.classify("msg", null, false, false, false, NotificationParser.NO_PROGRESS, null)
        )
    }

    @Test
    fun anAnsweredCallIsNoIncomingCall() {
        val style = "android.app.Notification\$CallStyle"
        fun kind(type: Int, fullScreen: Boolean) = NotificationParser.classify(
            "call", style, true, false, true, NotificationParser.NO_PROGRESS, null, type, fullScreen)
        assertEquals(NotificationKind.ONGOING_CALL, kind(NotificationParser.CALL_ONGOING, true))
        assertEquals(NotificationKind.ONGOING_CALL, kind(NotificationParser.CALL_UNKNOWN, false))
        assertEquals(NotificationKind.CALL, kind(NotificationParser.CALL_SCREENING, false))
    }

    @Test
    fun keepsTheSubjectOfAMail() {
        assertEquals("Your code is 482913\nHello", NotificationParser.body("Your code is 482913", "Hello"))
        assertEquals("Subject\nHello", NotificationParser.body("Subject", "Subject\nHello"))
        assertEquals("Hello", NotificationParser.body("Hello", null))
    }

    @Test
    fun sendIsNotTheEndOfACall() {
        assertEquals(-1, NotificationParser.findCallActionIndex(listOf("Send message", "Unmute"), CallAction.DECLINE))
        assertEquals(-1, NotificationParser.findCallActionIndex(listOf("Unmute"), CallAction.SILENCE))
        assertEquals(1, NotificationParser.findCallActionIndex(listOf("Send message", "Hang up"), CallAction.DECLINE))
    }

    @Test
    fun skipsTheStateOfThePhone() {
        assertTrue(NotificationParser.shouldSkip("android", false, false, NotificationKind.ALERT, "USB debugging connected", "Tap", true))
        assertFalse(NotificationParser.shouldSkip("com.android.dialer", false, true, NotificationKind.LIVE_UPDATE, "Sara", "Ongoing", true))
    }

    @Test
    fun detectsAndroidRedactedOtpContent() {
        assertTrue(NotificationParser.isRedacted("Messages", "Sensitive notification content hidden"))
        assertTrue(NotificationParser.isRedacted("Bank", "Contents hidden"))
        assertTrue(NotificationParser.isRedacted("Messages", "Contenido oculto", "Contenido oculto"))
        assertFalse(NotificationParser.isRedacted("Messages", "Your login code is 482910"))
    }

    @Test
    fun normalizesProgressAndLiveStatus() {
        assertEquals(50, NotificationParser.normalizeProgress(50, 100, false))
        assertEquals(NotificationParser.NO_PROGRESS, NotificationParser.normalizeProgress(50, 100, true))
        assertEquals(NotificationParser.NO_PROGRESS, NotificationParser.normalizeProgress(-1, 100, false))
        assertEquals("4 min", NotificationParser.extractLiveStatus("4 min", "Uber", "Driver arriving", "Silver Prius", 60))
        assertEquals("60%", NotificationParser.extractLiveStatus(null, null, "Downloading", "Almost done", 60))
    }

    @Test
    fun matchesCallActionsAndCapsActionLabels() {
        val actions = listOf("Answer", "Decline", "Silence")
        assertEquals(1, NotificationParser.findCallActionIndex(actions, CallAction.DECLINE))
        assertEquals(2, NotificationParser.findCallActionIndex(actions, CallAction.SILENCE))
        assertEquals(-1, NotificationParser.findCallActionIndex(listOf("Answer"), CallAction.DECLINE))
        assertEquals("Mark read\nArchive\nMute", NotificationParser.formatActions(listOf("Mark\nread", "Archive", "Mute", "Extra")))
    }

    @Test
    fun skipsOwnPackageAndEmptyAlerts() {
        assertTrue(NotificationParser.shouldSkip("dev.mirror.companion", false, false, NotificationKind.ALERT, "Mirror", "Syncing"))
        assertTrue(NotificationParser.shouldSkip("com.whatsapp", true, false, NotificationKind.ALERT, "3 messages", ""))
        assertFalse(NotificationParser.shouldSkip("com.whatsapp", false, false, NotificationKind.ALERT, "Alice", "Hello"))
        assertFalse(NotificationParser.shouldSkip("com.ubercab", false, true, NotificationKind.LIVE_UPDATE, "Uber", "4 min away"))
    }

    @Test
    fun aPlayerIsNoLiveUpdate() {
        assertTrue(NotificationParser.isPlayer("android.app.Notification\$MediaStyle"))
        assertTrue(NotificationParser.isPlayer("android.app.Notification\$DecoratedMediaCustomViewStyle"))
        assertFalse(NotificationParser.isPlayer("android.app.Notification\$MessagingStyle"))
        assertFalse(NotificationParser.isPlayer(null))
    }
}
