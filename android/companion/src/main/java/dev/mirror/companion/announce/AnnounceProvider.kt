package dev.mirror.companion.announce

import android.content.ContentProvider
import android.content.ContentValues
import android.database.Cursor
import android.net.Uri
import android.os.Binder
import android.os.Bundle
import android.os.IBinder
import android.os.Process
import android.os.RemoteException
import dev.mirror.link.AnnounceChannel

/** Announces the helper in the local network for as long as it runs. Answers `adb shell` only. */
class AnnounceProvider : ContentProvider() {
    /** The helper watches it, to learn when this process ends. */
    private val own = Binder()
    private lateinit var announcement: Announcement

    override fun onCreate(): Boolean {
        val context = context ?: return false
        announcement = Announcement(BonjourBoard(context) { announcement.failed() })
        return true
    }

    override fun call(method: String, arg: String?, extras: Bundle?): Bundle? {
        if (Binder.getCallingUid() != Process.SHELL_UID) {
            throw SecurityException("Only Mirror's helper may call this.")
        }
        if (method != AnnounceChannel.METHOD) return null
        val helper = extras?.getBinder(AnnounceChannel.BINDER) ?: return null
        // Android checks who announces. That has to be this app and not the caller.
        val identity = Binder.clearCallingIdentity()
        try {
            if (!announcement.begin(helper, extras.getInt(AnnounceChannel.PORT))) return null
            watch(helper)
        } finally {
            Binder.restoreCallingIdentity(identity)
        }
        return Bundle().apply { putBinder(AnnounceChannel.BINDER, own) }
    }

    private fun watch(helper: IBinder) {
        try {
            helper.linkToDeath({ announcement.end(helper) }, 0)
        } catch (_: RemoteException) {
            announcement.end(helper)
        }
    }

    override fun query(uri: Uri, p: Array<String>?, s: String?, a: Array<String>?, o: String?): Cursor? = null
    override fun getType(uri: Uri): String? = null
    override fun insert(uri: Uri, values: ContentValues?): Uri? = null
    override fun delete(uri: Uri, s: String?, a: Array<String>?): Int = 0
    override fun update(uri: Uri, values: ContentValues?, s: String?, a: Array<String>?): Int = 0
}
