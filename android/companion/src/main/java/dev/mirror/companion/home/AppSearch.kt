package dev.mirror.companion.home

import java.text.Normalizer
import java.util.Locale

/** Finds apps by name. Capital letters and accents make no difference. */
object AppSearch {
    private val MARKS = Regex("\\p{Mn}+")
    private val GAPS = Regex("[^\\p{L}\\p{N}]+")

    /** Best first: the name starts with the words typed, then one of its words does, then its initials, then any part. */
    fun find(query: String, apps: List<AppInfo>): List<AppInfo> {
        val wanted = simplify(query).trim()
        if (wanted.isEmpty()) return emptyList()
        return apps.byName()
            .mapNotNull { app -> rank(wanted, simplify(app.label))?.let { it to app } }
            .sortedBy { it.first }
            .map { it.second }
    }

    private fun rank(wanted: String, name: String): Int? {
        val words = name.split(GAPS).filter { it.isNotEmpty() }
        return when {
            name.startsWith(wanted) -> 0
            words.any { it.startsWith(wanted) } || name.contains(" $wanted") -> 1
            words.size > 1 && words.joinToString("") { it.take(1) }.startsWith(wanted) -> 2
            name.contains(wanted) -> 3
            else -> null
        }
    }

    private fun simplify(text: String): String =
        Normalizer.normalize(text, Normalizer.Form.NFKD).replace(MARKS, "").lowercase(Locale.ROOT)
}
