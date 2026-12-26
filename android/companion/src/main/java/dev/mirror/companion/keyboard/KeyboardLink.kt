package dev.mirror.companion.keyboard

import android.os.Binder
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.Parcel
import android.os.Process
import android.os.RemoteException
import android.util.Log
import dev.mirror.link.KeyboardChannel
import dev.mirror.link.LinkMessage
import dev.mirror.link.LinkMessages.Side
import java.io.IOException

/**
 * The connection between the helper and the keyboard. Android makes a new [MirrorKeyboard] for each display, so
 * the connection lives here. Everything but [connect] and the binder runs on the main thread.
 */
object KeyboardLink {
    /** Between two text fields there is none for a moment. What the Mac types then waits this long. */
    private const val WAIT_MS = 1_000L
    private const val TAG = "MirrorKeyboard"

    private val main by lazy { Handler(Looper.getMainLooper()) }
    private val waiting = ArrayDeque<LinkMessage>()
    private val drop = Runnable { waiting.clear() }

    @Volatile private var helper: IBinder? = null
    private var keyboard: MirrorKeyboard? = null

    val isHeld: Boolean get() = helper != null

    /** On a binder thread. The last helper that calls counts. */
    fun connect(caller: IBinder): IBinder {
        helper = caller
        try {
            caller.linkToDeath({ main.post { died(caller) } }, 0)
        } catch (e: RemoteException) {
            helper = null
        }
        return Ear()
    }

    private fun died(caller: IBinder) {
        if (helper !== caller) return
        helper = null
        keyboard?.leave()
    }

    fun use(new: MirrorKeyboard) {
        keyboard = new
    }

    fun release(old: MirrorKeyboard) {
        if (keyboard === old) keyboard = null
    }

    fun flush() {
        val open = keyboard?.takeIf { it.canType }
        if (open == null) {
            if (waiting.isNotEmpty() && !main.hasCallbacks(drop)) main.postDelayed(drop, WAIT_MS)
            return
        }
        main.removeCallbacks(drop)
        while (waiting.isNotEmpty()) open.type(waiting.removeFirst())
    }

    fun send(displayId: Int, message: LinkMessage) {
        val frame = try {
            message.frame()
        } catch (e: IOException) {
            Log.w(TAG, "A message does not fit", e)
            return
        }
        tell(KeyboardChannel.MESSAGE) {
            it.writeInt(displayId)
            it.writeByteArray(frame)
        }
    }

    fun left() = tell(KeyboardChannel.LEFT) {}

    private fun tell(code: Int, write: (Parcel) -> Unit) {
        val to = helper ?: return
        val data = Parcel.obtain()
        try {
            data.writeInterfaceToken(KeyboardChannel.INTERFACE)
            write(data)
            to.transact(code, data, null, IBinder.FLAG_ONEWAY)
        } catch (e: RemoteException) {
            Log.w(TAG, "The helper does not listen", e)
        } finally {
            data.recycle()
        }
    }

    /** What the helper calls. */
    private class Ear : Binder() {
        override fun onTransact(code: Int, data: Parcel, reply: Parcel?, flags: Int): Boolean {
            if (code != KeyboardChannel.MESSAGE && code != KeyboardChannel.LEAVE) return super.onTransact(code, data, reply, flags)
            if (getCallingUid() != Process.SHELL_UID) throw SecurityException("Only Mirror's helper may call this.")
            data.enforceInterface(KeyboardChannel.INTERFACE)
            if (code == KeyboardChannel.LEAVE) {
                main.post { keyboard?.leave() }
                return true
            }
            try {
                val message = KeyboardChannel.read(data.createByteArray(), Side.MAC)
                main.post {
                    waiting.addLast(message)
                    flush()
                }
            } catch (e: IOException) {
                Log.w(TAG, "A message of the helper cannot be read", e)
            }
            return true
        }
    }
}
