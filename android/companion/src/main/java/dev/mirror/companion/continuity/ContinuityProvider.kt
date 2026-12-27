package dev.mirror.companion.continuity

import android.content.ContentProvider
import android.content.ContentValues
import android.database.Cursor
import android.net.Uri
import android.os.Binder
import android.os.Bundle
import android.os.Process
import dev.mirror.link.ContinuityChannel

/** Hands the helper a Binder to [ContinuityLink]. Answers `adb shell` only. */
class ContinuityProvider : ContentProvider() {
    override fun onCreate(): Boolean = true

    override fun call(method: String, arg: String?, extras: Bundle?): Bundle? {
        if (Binder.getCallingUid() != Process.SHELL_UID) {
            throw SecurityException("Only Mirror's helper may call this.")
        }
        if (method != ContinuityChannel.METHOD) return null
        val helper = extras?.getBinder(ContinuityChannel.BINDER) ?: return null
        return Bundle().apply { putBinder(ContinuityChannel.BINDER, ContinuityLink.connect(helper)) }
    }

    override fun query(uri: Uri, p: Array<String>?, s: String?, a: Array<String>?, o: String?): Cursor? = null
    override fun getType(uri: Uri): String? = null
    override fun insert(uri: Uri, values: ContentValues?): Uri? = null
    override fun delete(uri: Uri, s: String?, a: Array<String>?): Int = 0
    override fun update(uri: Uri, values: ContentValues?, s: String?, a: Array<String>?): Int = 0
}
