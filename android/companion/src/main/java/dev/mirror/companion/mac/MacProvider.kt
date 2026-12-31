package dev.mirror.companion.mac

import android.content.ContentProvider
import android.content.ContentValues
import android.database.Cursor
import android.net.Uri
import android.os.Binder
import android.os.Bundle
import android.os.Process
import dev.mirror.companion.scan.ScanBoard
import dev.mirror.link.MacChannel

/** Hands the helper a Binder to [MacLink]. Answers `adb shell` only. */
class MacProvider : ContentProvider() {
    override fun onCreate(): Boolean {
        context?.let { MacLink.start(it.applicationContext) }
        return true
    }

    override fun call(method: String, arg: String?, extras: Bundle?): Bundle? {
        // Android checks the manifest's permission for data only, not for calls.
        if (Binder.getCallingUid() != Process.SHELL_UID) throw SecurityException("Only Mirror's helper may call this.")
        // The Mac asks this over adb after the user scanned its code. See ScanBoard.
        if (method == "scanned") return ScanBoard.password(arg)?.let { Bundle().apply { putString("code", it) } }
        if (method != MacChannel.METHOD) return null
        val helper = extras?.getBinder(MacChannel.BINDER) ?: return null
        return Bundle().apply { putBinder(MacChannel.BINDER, MacLink.connect(helper)) }
    }

    override fun query(uri: Uri, p: Array<String>?, s: String?, a: Array<String>?, o: String?): Cursor? = null
    override fun getType(uri: Uri): String? = null
    override fun insert(uri: Uri, values: ContentValues?): Uri? = null
    override fun delete(uri: Uri, s: String?, a: Array<String>?): Int = 0
    override fun update(uri: Uri, values: ContentValues?, s: String?, a: Array<String>?): Int = 0
}
