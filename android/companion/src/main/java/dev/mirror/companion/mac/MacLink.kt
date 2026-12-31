package dev.mirror.companion.mac

import android.annotation.SuppressLint
import android.content.Context
import android.net.Uri
import android.os.Binder
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.Parcel
import android.os.Process
import android.os.RemoteException
import android.util.Log
import dev.mirror.companion.share.ShareLink
import dev.mirror.companion.share.SharedFile
import dev.mirror.link.MacChannel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow

/** The connection between the helper and this app's own screens. See MacChannel for the layouts. */
@SuppressLint("StaticFieldLeak") // The application's context.
object MacLink {
    private const val TAG = "MirrorMac"

    private val main by lazy { Handler(Looper.getMainLooper()) }
    private lateinit var context: Context
    private lateinit var store: MacStore
    @Volatile private var helper: IBinder? = null

    private val macNow = MutableStateFlow(MacState())
    private val movingNow = MutableStateFlow<Moving?>(null)
    private val filesNow = MutableStateFlow<List<MovedFile>>(emptyList())
    private val sessionsNow = MutableStateFlow<List<MacSession>>(emptyList())
    private val forgottenNow = MutableStateFlow(false)

    /** Changed on the main thread only, as the others. */
    val mac: StateFlow<MacState> = macNow
    val moving: StateFlow<Moving?> = movingNow
    val files: StateFlow<List<MovedFile>> = filesNow
    val sessions: StateFlow<List<MacSession>> = sessionsNow
    /** The user ended the pairing here, and no Mac came since. */
    val isForgotten: StateFlow<Boolean> = forgottenNow

    /** Where each file came from that the user gave, for the history. */
    private val given = HashMap<String, String>()

    fun start(application: Context) {
        context = application
        store = MacStore(application)
        macNow.value = MacState(store.name, lastSeen = store.lastSeen)
        filesNow.value = store.files
        sessionsNow.value = store.sessions
        forgottenNow.value = store.isForgotten
    }

    fun connect(caller: IBinder): IBinder {
        helper = caller
        try {
            caller.linkToDeath({ main.post { ended(caller) } }, 0)
        } catch (_: RemoteException) {
            helper = null
        }
        return Ear()
    }

    private fun ended(caller: IBinder) {
        if (helper !== caller) return
        helper = null
        show(macNow.value.name, Reach.AWAY, 0)
    }

    // What the user does

    /** The user looks at the app. The answer comes as a new state. */
    fun look() {
        val to = helper
        if (to != null && to.isBinderAlive) tell(MacChannel.LOOK) {}
        // The helper watches this address, and connects.
        else runCatching { context.contentResolver.notifyChange(Uri.parse(MacChannel.LOOK_ADDRESS), null) }
    }

    /** Not on the main thread. False when no Mac takes it. */
    fun give(text: String, addresses: List<Uri>): Boolean {
        val items = addresses.take(SharedFile.MOST).associateBy { SharedFile.describe(context, it) }
        ShareLink.offer(items)
        main.post { items.forEach { (file, address) -> given[file.id.toString()] = address.toString() } }
        return ask(MacChannel.GIVE) {
            it.writeString(text)
            SharedFile.writeAll(it, items.keys.toList())
        }
    }

    /** Not on the main thread. False when no Mac takes it, or when the file is gone. */
    fun giveAgain(file: MovedFile): Boolean {
        if (file.address.isNotEmpty() && give("", listOf(Uri.parse(file.address)))) return true
        val shared = runCatching { SharedFile(java.util.UUID.fromString(file.id), file.name, file.mime, file.size) }.getOrNull() ?: return false
        return ask(MacChannel.GIVE_AGAIN) {
            shared.write(it)
            it.writeInt(if (file.inDownload) 1 else 0)
        }
    }

    fun disconnect() = tell(MacChannel.DISCONNECT) {}

    /** The helper ends right after it, and [ended] follows. */
    fun forget() {
        tell(MacChannel.FORGET) {}
        store.forget()
        macNow.value = MacState()
        filesNow.value = emptyList()
        sessionsNow.value = emptyList()
        movingNow.value = null
        forgottenNow.value = true
        SessionNotice.end(context)
        MacShortcut.remove(context)
    }

    fun remove(file: MovedFile) = keep(filesNow.value - file)

    fun putBack(file: MovedFile) = keep((filesNow.value + file).sortedByDescending { it.at })

    fun clearSessions() {
        sessionsNow.value = sessionsNow.value.filter { it.end == 0L }
        store.sessions = sessionsNow.value
    }

    // From the helper, on the main thread

    fun show(progress: Moving?) {
        movingNow.value = progress
    }

    private fun show(name: String?, reach: Reach, sessions: Int) {
        val old = macNow.value
        val now = System.currentTimeMillis()
        // Also the moment that it went away.
        val seen = if (reach == Reach.CONNECTED || old.reach == Reach.CONNECTED) now else old.lastSeen
        macNow.value = MacState(name, reach, sessions, seen)
        if (seen != old.lastSeen) store.lastSeen = seen
        if (name != null && name != store.name) store.name = name
        if (name != null) MacShortcut.show(context, name)
        if (reach == Reach.CONNECTED && forgottenNow.value) {
            forgottenNow.value = false
            store.isForgotten = false
        }
        val history = MacHistory.follow(sessionsNow.value, sessions, now)
        if (history != sessionsNow.value) {
            sessionsNow.value = history
            store.sessions = history
        }
        if (sessions > 0) SessionNotice.show(context, name) else SessionNotice.end(context)
    }

    private fun moved(file: SharedFile, toPhone: Boolean, inDownload: Boolean) {
        val id = file.id.toString()
        keep(MacHistory.add(filesNow.value, MovedFile(id, file.name, file.mime, file.size, toPhone, inDownload,
            System.currentTimeMillis(), given.remove(id).orEmpty())))
    }

    private fun keep(files: List<MovedFile>) {
        filesNow.value = files
        store.files = files
    }

    // Calls

    private fun tell(code: Int, write: (Parcel) -> Unit) {
        send(code, IBinder.FLAG_ONEWAY, null, write)
    }

    private fun ask(code: Int, write: (Parcel) -> Unit): Boolean {
        val reply = Parcel.obtain()
        try {
            return send(code, 0, reply, write) && reply.readInt() == 1
        } finally {
            reply.recycle()
        }
    }

    private fun send(code: Int, flags: Int, reply: Parcel?, write: (Parcel) -> Unit): Boolean {
        val to = helper ?: return false
        val data = Parcel.obtain()
        try {
            data.writeInterfaceToken(MacChannel.INTERFACE)
            write(data)
            return to.transact(code, data, reply, flags)
        } catch (e: RemoteException) {
            Log.w(TAG, "The helper does not listen", e)
            return false
        } finally {
            data.recycle()
        }
    }

    private class Ear : Binder() {
        override fun onTransact(code: Int, data: Parcel, reply: Parcel?, flags: Int): Boolean {
            if (code !in MacChannel.STATE..MacChannel.MOVED) return super.onTransact(code, data, reply, flags)
            if (getCallingUid() != Process.SHELL_UID) throw SecurityException("Only Mirror's helper may call this.")
            data.enforceInterface(MacChannel.INTERFACE)
            if (code == MacChannel.STATE) {
                val name = data.readString()?.trim()?.take(80)?.ifEmpty { null }
                val reach = Reach.entries.getOrElse(data.readInt()) { Reach.AWAY }
                val sessions = data.readInt()
                main.post { show(name ?: macNow.value.name, reach, sessions) }
            } else {
                val file = SharedFile.read(data)
                val toPhone = data.readInt() == 1
                val inDownload = data.readInt() == 1
                main.post { moved(file, toPhone, inDownload) }
            }
            return true
        }
    }
}
