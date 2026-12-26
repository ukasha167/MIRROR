package dev.mirror.companion.share

import android.content.ContentProvider
import android.content.ContentValues
import android.database.Cursor
import android.database.MatrixCursor
import android.net.Uri
import android.os.Binder
import android.os.Bundle
import android.os.ParcelFileDescriptor
import android.os.Process
import android.provider.OpenableColumns
import dev.mirror.link.ShareChannel
import java.io.FileNotFoundException

/** Gives apps the files of the Mac, and gives the helper a way to [ShareLink]. */
class ShareProvider : ContentProvider() {
    override fun onCreate(): Boolean {
        context?.let { ShareLink.start(it.applicationContext) }
        return true
    }

    override fun call(method: String, arg: String?, extras: Bundle?): Bundle? {
        // Android checks the manifest's permission for data only, not for calls.
        if (Binder.getCallingUid() != Process.SHELL_UID) throw SecurityException("Only Mirror's helper may call this.")
        if (method != ShareChannel.METHOD) return null
        val helper = extras?.getBinder(ShareChannel.BINDER) ?: return null
        return Bundle().apply { putBinder(ShareChannel.BINDER, ShareLink.connect(helper)) }
    }

    /** Waits until the Mac has sent the file. */
    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor {
        if (mode != "r") throw FileNotFoundException("A file of the Mac is only for reading.")
        val file = SharedFile.of(uri) ?: throw FileNotFoundException("Mirror has no such file.")
        return ShareLink.want(file.id)
    }

    override fun getType(uri: Uri): String? = SharedFile.of(uri)?.mime

    override fun query(uri: Uri, columns: Array<String>?, where: String?, values: Array<String>?, order: String?): Cursor? {
        val file = SharedFile.of(uri) ?: return null
        val known = mapOf(OpenableColumns.DISPLAY_NAME to file.name,
            OpenableColumns.SIZE to file.size.takeIf { it != SharedFile.UNKNOWN_SIZE })
        val asked = columns?.filter { it in known } ?: known.keys.toList()
        return MatrixCursor(asked.toTypedArray(), 1).apply { addRow(asked.map { known[it] }) }
    }

    override fun insert(uri: Uri, values: ContentValues?): Uri? = null
    override fun delete(uri: Uri, where: String?, values: Array<String>?) = 0
    override fun update(uri: Uri, content: ContentValues?, where: String?, values: Array<String>?) = 0
}
