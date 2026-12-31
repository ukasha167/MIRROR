package dev.mirror.companion.mac

import java.net.URLDecoder
import java.net.URLEncoder

/**
 * The histories as text, for Android's preferences. One line for each entry, its fields apart by tabs. A name may hold
 * any character, so names are encoded as in a web address. A line that cannot be read is left out.
 */
object MacLines {
    fun write(files: List<MovedFile>): String = files.joinToString("\n") {
        listOf(it.id, code(it.name), code(it.mime), it.size, flag(it.toPhone), flag(it.inDownload), it.at, code(it.address)).joinToString("\t")
    }

    fun files(text: String): List<MovedFile> = lines(text, 8) {
        MovedFile(it[0], plain(it[1]), plain(it[2]), it[3].toLong(), it[4] == "1", it[5] == "1", it[6].toLong(), plain(it[7]))
    }

    fun writeSessions(sessions: List<MacSession>): String = sessions.joinToString("\n") { "${it.start}\t${it.end}" }

    fun sessions(text: String): List<MacSession> = lines(text, 2) { MacSession(it[0].toLong(), it[1].toLong()) }

    private fun <T> lines(text: String, fields: Int, read: (List<String>) -> T): List<T> = text.split("\n").mapNotNull { line ->
        val parts = line.split("\t")
        if (parts.size != fields) null else runCatching { read(parts) }.getOrNull()
    }

    private fun code(text: String) = URLEncoder.encode(text, "UTF-8")
    private fun plain(text: String) = URLDecoder.decode(text, "UTF-8")
    private fun flag(on: Boolean) = if (on) "1" else "0"
}
