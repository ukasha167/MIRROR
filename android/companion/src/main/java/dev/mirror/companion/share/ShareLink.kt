package dev.mirror.companion.share

import android.annotation.SuppressLint
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.net.Uri
import android.os.Binder
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.Parcel
import android.os.ParcelFileDescriptor
import android.os.Process
import android.os.RemoteException
import android.util.Log
import dev.mirror.companion.mac.MacLink
import dev.mirror.companion.mac.Moving
import dev.mirror.link.LinkMessages.DragStep
import dev.mirror.link.ShareChannel
import java.io.FileNotFoundException
import java.io.IOException
import java.util.Collections
import java.util.UUID
import kotlin.concurrent.thread

/** The connection between the helper and this app for drags, copies and files. See ShareChannel for the layouts. */
@SuppressLint("StaticFieldLeak") // The application's context.
object ShareLink {
    private const val TAG = "MirrorShare"
    private const val MOST_KEPT = 1_000

    private val main by lazy { Handler(Looper.getMainLooper()) }
    private lateinit var context: Context
    @Volatile private var helper: IBinder? = null

    /** What an app dropped in a corner, or the user gave. The corner or SendActivity holds the right to read it. */
    private val taken: MutableMap<UUID, Uri> = Collections.synchronizedMap(object : LinkedHashMap<UUID, Uri>() {
        override fun removeEldestEntry(eldest: Map.Entry<UUID, Uri>) = size > MOST_KEPT
    })

    // On the main thread.
    private val corners = HashMap<Int, CornerActivity>()
    private val waiting = HashMap<Int, PreparedDrag>()

    class PreparedDrag(val id: Int, val files: List<SharedFile>)

    fun start(application: Context) {
        context = application
    }

    fun connect(caller: IBinder): IBinder {
        helper = caller
        try {
            caller.linkToDeath({ if (helper === caller) helper = null; main.post { ProgressNotice.end(context); MacLink.show(null) } }, 0)
        } catch (e: RemoteException) {
            helper = null
        }
        return Ear()
    }

    // Corners, on the main thread

    fun opened(display: Int, corner: CornerActivity) {
        corners[display] = corner
        waiting.remove(display)?.let { corner.prepare(it) }
    }

    fun closed(display: Int, corner: CornerActivity) {
        if (corners[display] === corner) corners.remove(display)
    }

    private fun prepare(display: Int, drag: PreparedDrag) {
        val corner = corners[display]
        if (corner == null) waiting[display] = drag else corner.prepare(drag)
    }

    // To the helper

    fun step(drag: Int, step: DragStep) = tell(ShareChannel.DRAG_STEP) {
        it.writeInt(drag)
        it.writeInt(step.value.toInt())
    }

    fun phoneDrag(display: Int, isActive: Boolean) = tell(ShareChannel.PHONE_DRAG) {
        it.writeInt(display)
        it.writeInt(if (isActive) 1 else 0)
    }

    /** Files that the user gives to the Mac without a drag. The helper opens them as those of a drag. */
    fun offer(items: Map<SharedFile, Uri>) = items.forEach { (file, address) -> taken[file.id] = address }

    fun dragTaken(display: Int, text: String, items: Map<SharedFile, Uri>) {
        offer(items)
        tell(ShareChannel.DRAG_TAKEN) {
            it.writeInt(display)
            it.writeString(text)
            SharedFile.writeAll(it, items.keys.toList())
        }
    }

    private fun tell(code: Int, write: (Parcel) -> Unit) {
        val to = helper ?: return
        val data = Parcel.obtain()
        try {
            data.writeInterfaceToken(ShareChannel.INTERFACE)
            write(data)
            to.transact(code, data, null, IBinder.FLAG_ONEWAY)
        } catch (e: RemoteException) {
            Log.w(TAG, "The helper does not listen", e)
        } finally {
            data.recycle()
        }
    }

    fun want(file: UUID): ParcelFileDescriptor {
        val to = helper ?: throw FileNotFoundException("The Mac is not connected.")
        val data = Parcel.obtain()
        val reply = Parcel.obtain()
        try {
            data.writeInterfaceToken(ShareChannel.INTERFACE)
            data.writeLong(file.mostSignificantBits)
            data.writeLong(file.leastSignificantBits)
            to.transact(ShareChannel.WANT_FILE, data, reply, 0)
            if (reply.readInt() != 1) throw FileNotFoundException(reply.readString())
            return ParcelFileDescriptor.CREATOR.createFromParcel(reply)
        } catch (e: RemoteException) {
            throw FileNotFoundException("The Mac is not connected.")
        } finally {
            data.recycle()
            reply.recycle()
        }
    }

    // From the helper

    private fun setClipboard(text: String?, html: String?, files: List<SharedFile>) {
        val types = files.map { it.mime }.distinct() + listOfNotNull("text/plain".takeIf { text != null }, "text/html".takeIf { html != null })
        val items = files.map { ClipData.Item(it.address) }.ifEmpty { return }
        val clip = ClipData(ShareChannel.LABEL, types.toTypedArray(), items[0])
        items.drop(1).forEach { clip.addItem(it) }
        if (text != null) clip.addItem(if (html == null) ClipData.Item(text) else ClipData.Item(text, html))
        context.getSystemService(ClipboardManager::class.java).setPrimaryClip(clip)
    }

    /** Through a pipe: the helper may not read the files of every app itself. */
    private fun open(id: UUID): ParcelFileDescriptor {
        val address = taken[id] ?: throw FileNotFoundException("The app does not give this file any more.")
        val input = context.contentResolver.openInputStream(address) ?: throw FileNotFoundException("The app gave no file.")
        val (output, end) = ParcelFileDescriptor.createPipe().let { it[0] to it[1] }
        thread(name = "share") {
            try {
                ParcelFileDescriptor.AutoCloseOutputStream(end).use { to -> input.use { it.copyTo(to, 1 shl 16) } }
            } catch (e: IOException) {
                Log.w(TAG, "A file ended early", e)
            }
        }
        return output
    }

    private class Ear : Binder() {
        override fun onTransact(code: Int, data: Parcel, reply: Parcel?, flags: Int): Boolean {
            if (code !in ShareChannel.PREPARE_DRAG..ShareChannel.CLOSE_CORNER) return super.onTransact(code, data, reply, flags)
            if (getCallingUid() != Process.SHELL_UID) throw SecurityException("Only Mirror's helper may call this.")
            data.enforceInterface(ShareChannel.INTERFACE)
            when (code) {
                ShareChannel.PREPARE_DRAG -> {
                    val display = data.readInt()
                    val drag = PreparedDrag(data.readInt(), SharedFile.readAll(data))
                    main.post { prepare(display, drag) }
                }
                ShareChannel.SET_CLIPBOARD -> {
                    val text = data.readString()
                    val html = data.readString()
                    val files = SharedFile.readAll(data)
                    main.post { setClipboard(text, html, files) }
                }
                ShareChannel.PROGRESS -> {
                    val title = data.readString().orEmpty()
                    val toPhone = data.readInt() == 1
                    val done = data.readLong()
                    val total = data.readLong()
                    main.post {
                        ProgressNotice.show(context, title, toPhone, done, total)
                        MacLink.show(if (total > 0) Moving(title, toPhone, done, total) else null)
                    }
                }
                ShareChannel.CLOSE_CORNER -> data.readInt().let { display -> main.post { corners[display]?.finishAndRemoveTask() } }
                else -> answer(UUID(data.readLong(), data.readLong()), reply ?: return true)
            }
            return true
        }

        private fun answer(id: UUID, reply: Parcel) {
            try {
                val file = open(id)
                reply.writeInt(1)
                file.writeToParcel(reply, android.os.Parcelable.PARCELABLE_WRITE_RETURN_VALUE)
            } catch (e: Exception) { // Another app's provider may throw anything.
                reply.writeInt(0)
                reply.writeString(e.message)
            }
        }
    }
}
