package dev.mirror.companion.gallery

import android.content.ContentProvider
import android.content.ContentValues
import android.database.Cursor
import android.net.Uri
import android.os.Binder
import android.os.Bundle
import android.os.Process

/** `content call` runs it, and waits until all pictures are there. Answers `adb shell` only. */
class GalleryProvider : ContentProvider() {
    override fun onCreate() = true

    /** `arg`: the name of one look, or null for all. */
    override fun call(method: String, arg: String?, extras: Bundle?): Bundle {
        if (Binder.getCallingUid() != Process.SHELL_UID) throw SecurityException("Only adb may call this.")
        val identity = Binder.clearCallingIdentity()
        try {
            return Bundle().apply { putInt("pictures", Gallery(context!!.applicationContext).draw(arg)) }
        } finally {
            Binder.restoreCallingIdentity(identity)
        }
    }

    override fun query(uri: Uri, p: Array<String>?, s: String?, a: Array<String>?, o: String?): Cursor? = null
    override fun getType(uri: Uri): String? = null
    override fun insert(uri: Uri, values: ContentValues?): Uri? = null
    override fun delete(uri: Uri, s: String?, a: Array<String>?) = 0
    override fun update(uri: Uri, values: ContentValues?, s: String?, a: Array<String>?) = 0
}
