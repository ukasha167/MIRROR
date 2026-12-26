package dev.mirror.companion.keyboard

/** The text around the caret, short enough to send with each key. Positions count UTF-16 units, as on the Mac. */
data class TextWindow(val text: String, val start: Int, val end: Int) {
    companion object {
        const val BEFORE = 1_000
        const val AFTER = 200
        /** Of a longer selection the Mac gets the start only. */
        const val SELECTED = 2_000
        val EMPTY = TextWindow("", 0, 0)

        /** The app says where the selection is, so the numbers may be wrong. */
        fun of(text: CharSequence, selectionStart: Int, selectionEnd: Int): TextWindow {
            val start = minOf(selectionStart, selectionEnd).coerceIn(0, text.length)
            val end = maxOf(selectionStart, selectionEnd).coerceIn(0, text.length)
            val from = maxOf(0, start - BEFORE)
            val stop = minOf(end, start + SELECTED)
            // After a selection that is cut, the text that follows is not its neighbour.
            val to = if (stop < end) stop else minOf(text.length, end + AFTER)
            return TextWindow(whole(text.substring(from, to)), start - from, stop - from)
        }

        /** Half an emoji at an edge has no UTF-8. The mark that takes its place is as long. */
        private fun whole(text: String): String {
            val all = StringBuilder(text)
            var at = 0
            while (at < all.length) {
                val isPair = all[at].isHighSurrogate() && at + 1 < all.length && all[at + 1].isLowSurrogate()
                if (!isPair && all[at].isSurrogate()) all.setCharAt(at, '\uFFFD')
                at += if (isPair) 2 else 1
            }
            return all.toString()
        }
    }
}
