package dev.mirror.companion.keyboard

import android.os.SystemClock
import android.view.InputDevice
import android.view.KeyCharacterMap
import android.view.KeyEvent
import android.view.inputmethod.InputConnection
import dev.mirror.link.LinkMessages.EditText
import dev.mirror.link.LinkMessages.PressKey
import dev.mirror.link.LinkMessages.TextAction

/** Does in one text field what the Mac's text input asks for. */
class TextEditor(caret: Int) {
    /** Where the selection starts in the whole text, or -1. The app tells it a moment after each change. */
    private var caret = caret
    /** Where the marked text starts, or -1. */
    private var markedAt = -1
    private var isMarkSeen = false

    /** Text is marked: an input method on the Mac still works on it. */
    var isMarked = false
        private set

    /** The app may not have handled the last key. */
    private var isKeyOpen = false

    fun apply(edit: EditText, to: InputConnection) {
        settle(to)
        to.beginBatchEdit()
        when (edit.action) {
            TextAction.INSERT -> {
                val moved = replace(edit, to)
                to.commitText(edit.text, 1)
                if (moved != null) to.setSelection(moved, moved)
                // The app says so too, but more text may come before that.
                caret = moved ?: if (caret < 0) -1 else (if (markedAt >= 0) markedAt else caret - edit.length) + edit.text.length
                unmarked()
            }
            TextAction.MARK -> mark(edit, to)
            TextAction.UNMARK -> {
                to.finishComposingText()
                unmarked()
            }
        }
        to.endBatchEdit()
    }

    private fun mark(edit: EditText, to: InputConnection) {
        replace(edit, to)
        if (!isMarked) {
            markedAt = if (caret < 0) -1 else caret - edit.length
            isMarkSeen = false
        }
        to.setComposingText(edit.text, 1)
        if (edit.text.isEmpty()) {
            to.finishComposingText()
            unmarked()
            return
        }
        isMarked = true
        val inside = markedAt + edit.caret
        if (markedAt >= 0 && edit.caret < edit.text.length) to.setSelection(inside, inside)
    }

    /**
     * Takes away the text that the new one replaces: `length` units, from `before` units left of the caret. When it
     * does not end at the caret, it becomes the selection. The result is where the caret goes after that, or null.
     */
    private fun replace(edit: EditText, to: InputConnection): Int? {
        if (edit.length == 0) return null
        if (edit.length == edit.before) {
            to.deleteSurroundingText(edit.before, 0)
            return null
        }
        val start = caret - edit.before
        if (caret < 0 || start < 0) return null
        to.setSelection(start, start + edit.length)
        val isLeftOfCaret = edit.length < edit.before
        return if (isLeftOfCaret && edit.action == TextAction.INSERT) caret + edit.text.length - edit.length else null
    }

    private fun unmarked() {
        isMarked = false
        markedAt = -1
    }

    /** The app moved its selection or its marked text, by itself or after an edit. -1 for no marked text. */
    fun moved(selectionStart: Int, marked: Int) {
        caret = selectionStart
        if (!isMarked) return
        if (marked >= 0) {
            markedAt = marked
            isMarkSeen = true
        } else if (isMarkSeen) {
            // News from before the text was marked would say the same, so it counts only after the app showed it once.
            unmarked()
        }
    }

    /**
     * Returns when the app has handled the last key. A key takes one more turn in the app's queue than text does, so
     * a letter right after it would come first, and Backspace would delete that letter. The answer to the first
     * question says that the key is in the queue, and the answer to the second that it has left it.
     */
    fun settle(to: InputConnection) {
        if (!isKeyOpen) return
        isKeyOpen = false
        repeat(2) { to.getTextBeforeCursor(1, 0) }
    }

    fun press(key: PressKey, to: InputConnection) {
        isKeyOpen = true
        val now = SystemClock.uptimeMillis()
        val meta = KeyEvent.normalizeMetaState(key.modifiers.toInt())
        for (action in intArrayOf(KeyEvent.ACTION_DOWN, KeyEvent.ACTION_UP)) {
            to.sendKeyEvent(
                KeyEvent(now, now, action, key.key, 0, meta, KeyCharacterMap.VIRTUAL_KEYBOARD, 0, 0, InputDevice.SOURCE_KEYBOARD),
            )
        }
    }
}
