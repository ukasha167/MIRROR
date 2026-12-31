package dev.mirror.companion.share

import android.content.Context
import android.net.Uri
import android.os.Parcel
import android.provider.OpenableColumns
import android.util.Log
import dev.mirror.link.ShareChannel
import java.util.UUID

/** A file that the Mac offers, or that an app on the phone gave to Mirror. */
data class SharedFile(val id: UUID, val name: String, val mime: String, val size: Long) {
    /** Holds everything about the file, so that it stays good after Android ends this process. */
    val address: Uri
        get() = Uri.Builder().scheme("content").authority(ShareChannel.AUTHORITY).appendPath(id.toString()).appendPath(name)
            .appendQueryParameter(TYPE, mime).appendQueryParameter(SIZE, size.toString()).build()

    fun write(to: Parcel) {
        to.writeLong(id.mostSignificantBits)
        to.writeLong(id.leastSignificantBits)
        to.writeString(name)
        to.writeString(mime)
        to.writeLong(size)
    }

    companion object {
        const val UNKNOWN_SIZE = -1L
        const val ANY_TYPE = "application/octet-stream"
        private const val TYPE = "type"
        private const val SIZE = "size"
        const val MOST = 100

        /** Null for an address that is not ours. */
        fun of(address: Uri): SharedFile? {
            val path = address.pathSegments
            if (path.size != 2) return null
            val id = runCatching { UUID.fromString(path[0]) }.getOrNull() ?: return null
            return SharedFile(id, path[1], address.getQueryParameter(TYPE).orEmpty().ifEmpty { ANY_TYPE },
                address.getQueryParameter(SIZE)?.toLongOrNull() ?: UNKNOWN_SIZE)
        }

        fun readAll(from: Parcel): List<SharedFile> {
            val count = from.readInt()
            require(count in 0..MOST) { "$count files. Expected at most $MOST." }
            return List(count) { read(from) }
        }

        fun read(from: Parcel) =
            SharedFile(UUID(from.readLong(), from.readLong()), from.readString().orEmpty(), from.readString().orEmpty(), from.readLong())

        /** Another app answers, and may take its time. So not on the main thread. */
        fun describe(context: Context, address: Uri): SharedFile {
            var name = ""
            var size = UNKNOWN_SIZE
            var mime = ""
            try {
                mime = context.contentResolver.getType(address).orEmpty()
                context.contentResolver.query(address, arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE), null, null, null)?.use {
                    if (it.moveToFirst()) {
                        val names = it.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                        val sizes = it.getColumnIndex(OpenableColumns.SIZE)
                        if (names >= 0) name = it.getString(names).orEmpty()
                        if (sizes >= 0 && !it.isNull(sizes)) size = it.getLong(sizes)
                    }
                }
            } catch (e: RuntimeException) {
                Log.w("MirrorShare", "A file has no name", e)
            }
            return SharedFile(UUID.randomUUID(), name, mime, size)
        }

        fun writeAll(to: Parcel, files: List<SharedFile>) {
            to.writeInt(files.size)
            files.forEach { it.write(to) }
        }
    }
}
