package dev.mirror.companion.continuity

import android.annotation.SuppressLint
import android.content.Context
import android.os.Binder
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.Parcel
import android.os.Process
import android.os.RemoteException
import android.util.Log
import dev.mirror.link.ContinuityChannel
import dev.mirror.link.LinkMessages.CallAction
import dev.mirror.link.LinkMessages.MediaAction

/** Binder bridge between the helper (shell user) and MirrorNotificationService. */
@SuppressLint("StaticFieldLeak")
object ContinuityLink {
    private const val TAG = "MirrorContinuity"

    interface Listener {
        fun syncAll()
        /** The user chose other apps for the Mac. */
        fun choiceChanged()
        fun reply(key: String, text: String)
        fun invokeAction(key: String, index: Int)
        fun dismiss(key: String)
        fun open(key: String, display: Int)
        fun mediaCommand(action: MediaAction)
        fun seekMedia(positionMs: Long)
        fun callCommand(key: String, action: CallAction)
        fun answerCall(key: String)
        fun hangUp(key: String)
    }

    private val main by lazy { Handler(Looper.getMainLooper()) }
    @Volatile private var helper: IBinder? = null
    @Volatile private var service: Listener? = null

    fun attach(listener: Listener) {
        service = listener
    }

    fun detach(listener: Listener) {
        if (service === listener) service = null
    }

    fun choiceChanged() {
        main.post { service?.choiceChanged() }
    }

    fun connect(caller: IBinder): IBinder {
        helper = caller
        try {
            caller.linkToDeath({ if (helper === caller) helper = null }, 0)
        } catch (_: RemoteException) {
            helper = null
        }
        // The helper asks for the list with SYNC.
        return Ear()
    }

    // To the helper

    fun sendNotification(notice: ParsedNotice) = tell(ContinuityChannel.NOTIFICATION) {
        it.writeString(notice.key)
        it.writeString(notice.app)
        it.writeString(notice.appLabel)
        it.writeString(notice.title)
        it.writeString(notice.text)
        it.writeLong(notice.timestampMs)
        it.writeInt(notice.kind.value.toInt())
        it.writeInt(if (notice.clearable) 1 else 0)
        it.writeString(notice.replyLabel)
        it.writeString(notice.actions)
        it.writeString(notice.liveStatus)
        it.writeInt(notice.progress)
        it.writeLong(notice.chronometerEndMs)
        it.writeInt(notice.accentColor)
        it.writeByteArray(notice.icon)
        it.writeInt(if (notice.redacted) 1 else 0)
        it.writeInt(if (notice.quiet) 1 else 0)
    }

    fun sendRemoved(key: String) = tell(ContinuityChannel.REMOVED) {
        it.writeString(key)
    }

    fun sendNowPlaying(media: ParsedMedia) = tell(ContinuityChannel.NOW_PLAYING) {
        it.writeInt(if (media.active) 1 else 0)
        it.writeInt(if (media.playing) 1 else 0)
        it.writeString(media.app)
        it.writeString(media.appLabel)
        it.writeString(media.title)
        it.writeString(media.artist)
        it.writeString(media.album)
        it.writeLong(media.durationMs)
        it.writeLong(media.positionMs)
        it.writeByteArray(media.artwork)
    }

    private fun tell(code: Int, write: (Parcel) -> Unit) {
        val to = helper ?: return
        val data = Parcel.obtain()
        try {
            data.writeInterfaceToken(ContinuityChannel.INTERFACE)
            write(data)
            to.transact(code, data, null, IBinder.FLAG_ONEWAY)
        } catch (e: RemoteException) {
            Log.w(TAG, "Helper continuity listener is gone", e)
        } finally {
            data.recycle()
        }
    }

    // From the helper

    private class Ear : Binder() {
        override fun onTransact(code: Int, data: Parcel, reply: Parcel?, flags: Int): Boolean {
            if (code !in ContinuityChannel.SYNC..ContinuityChannel.SEEK) {
                return super.onTransact(code, data, reply, flags)
            }
            if (getCallingUid() != Process.SHELL_UID) {
                throw SecurityException("Only Mirror's helper may call this.")
            }
            data.enforceInterface(ContinuityChannel.INTERFACE)
            when (code) {
                ContinuityChannel.SYNC -> main.post { service?.syncAll() }
                ContinuityChannel.REPLY -> {
                    val key = data.readString().orEmpty()
                    val text = data.readString().orEmpty()
                    main.post { service?.reply(key, text) }
                }
                ContinuityChannel.ACTION -> {
                    val key = data.readString().orEmpty()
                    val index = data.readInt()
                    main.post { service?.invokeAction(key, index) }
                }
                ContinuityChannel.DISMISS -> {
                    val key = data.readString().orEmpty()
                    main.post { service?.dismiss(key) }
                }
                ContinuityChannel.OPEN -> {
                    val key = data.readString().orEmpty()
                    val display = data.readInt()
                    main.post { service?.open(key, display) }
                }
                ContinuityChannel.MEDIA_COMMAND -> {
                    val raw = data.readInt()
                    val action = MediaAction.values().firstOrNull { it.value.toInt() == raw } ?: return true
                    main.post { service?.mediaCommand(action) }
                }
                ContinuityChannel.SEEK -> {
                    val place = data.readLong()
                    main.post { service?.seekMedia(place) }
                }
                ContinuityChannel.ANSWER_CALL -> {
                    val key = data.readString().orEmpty()
                    main.post { service?.answerCall(key) }
                }
                ContinuityChannel.HANG_UP -> {
                    val key = data.readString().orEmpty()
                    main.post { service?.hangUp(key) }
                }
                ContinuityChannel.CALL_COMMAND -> {
                    val key = data.readString().orEmpty()
                    val raw = data.readInt()
                    val action = CallAction.values().firstOrNull { it.value.toInt() == raw } ?: return true
                    main.post { service?.callCommand(key, action) }
                }
            }
            return true
        }
    }
}
