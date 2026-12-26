package dev.mirror.companion.keyboard

import android.content.ContentProvider
import android.content.ContentValues
import android.net.Uri
import android.os.Binder
import android.os.Bundle
import android.os.Process
import dev.mirror.link.KeyboardChannel

/** Gives the helper, which runs as the adb shell user, a way to [MirrorKeyboard]. It holds no data. */
class KeyboardProvider : ContentProvider() {
    override fun onCreate() = true

    override fun call(method: String, arg: String?, extras: Bundle?): Bundle? {
        // Android checks the manifest's permission for data only, not for calls.
        if (Binder.getCallingUid() != Process.SHELL_UID) throw SecurityException("Only Mirror's helper may call this.")
        if (method != KeyboardChannel.METHOD) return null
        val helper = extras?.getBinder(KeyboardChannel.BINDER) ?: return null
        return Bundle().apply { putBinder(KeyboardChannel.BINDER, KeyboardLink.connect(helper)) }
    }

    override fun query(uri: Uri, columns: Array<String>?, where: String?, values: Array<String>?, order: String?) = null
    override fun getType(uri: Uri): String? = null
    override fun insert(uri: Uri, values: ContentValues?): Uri? = null
    override fun delete(uri: Uri, where: String?, values: Array<String>?) = 0
    override fun update(uri: Uri, content: ContentValues?, where: String?, values: Array<String>?) = 0
}
