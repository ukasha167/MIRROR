package dev.mirror.companion.keyboard

import android.text.InputType
import android.view.inputmethod.InputConnection
import dev.mirror.link.LinkMessages.EditText
import dev.mirror.link.LinkMessages.PressKey
import dev.mirror.link.LinkMessages.TextAction
import dev.mirror.link.LinkMessages.TextKind
import java.lang.reflect.Proxy
import org.junit.Assert.assertEquals
import org.junit.Test

class TextEditorTest {
    private val calls = mutableListOf<String>()
    private val field = Proxy.newProxyInstance(javaClass.classLoader, arrayOf(InputConnection::class.java)) { _, method, values ->
        if (!method.name.endsWith("BatchEdit")) calls += (listOf(method.name) + values.orEmpty()).joinToString(" ")
        if (method.returnType == Boolean::class.javaPrimitiveType) true else null
    } as InputConnection

    private fun edit(action: TextAction, text: String = "", before: Int = 0, length: Int = 0, caret: Int = text.length) =
        EditText(1, action, before, length, text, caret)

    private fun TextEditor.done(edit: EditText): List<String> {
        calls.clear()
        apply(edit, field)
        return calls.toList()
    }

    @Test fun aLetterWaitsUntilTheAppHasHandledTheKeyBeforeIt() {
        val editor = TextEditor(1)
        editor.press(PressKey(1, 67, 0), field)
        editor.press(PressKey(2, 67, 0), field)
        val wait = "getTextBeforeCursor 1 0"
        assertEquals(listOf(wait, wait, "commitText w 1"), editor.done(edit(TextAction.INSERT, "w")))
        assertEquals(listOf("commitText o 1"), editor.done(edit(TextAction.INSERT, "o")))
    }

    @Test fun insertsText() {
        assertEquals(listOf("commitText سلام 1"), TextEditor(0).done(edit(TextAction.INSERT, "سلام")))
    }

    @Test fun anAccentReplacesTheLetterBeforeTheCaret() {
        assertEquals(listOf("deleteSurroundingText 1 0", "commitText é 1"),
            TextEditor(5).done(edit(TextAction.INSERT, "é", before = 1, length = 1)))
    }

    @Test fun aWordFurtherLeftIsReplacedAndTheCaretStays() {
        // "teh cat|" to "the cats|" in the first word.
        assertEquals(listOf("setSelection 0 3", "commitText them 1", "setSelection 8 8"),
            TextEditor(7).done(edit(TextAction.INSERT, "them", before = 7, length = 3)))
        // Without a known caret nothing may be deleted.
        assertEquals(listOf("commitText them 1"), TextEditor(-1).done(edit(TextAction.INSERT, "them", before = 7, length = 3)))
    }

    @Test fun marksTextWithTheCaretInside() {
        val editor = TextEditor(4)
        assertEquals(listOf("setComposingText ni 1"), editor.done(edit(TextAction.MARK, "ni")))
        assertEquals(true, editor.isMarked)
        assertEquals(listOf("setComposingText nihao 1", "setSelection 6 6"), editor.done(edit(TextAction.MARK, "nihao", caret = 2)))
        assertEquals(listOf("commitText 你好 1"), editor.done(edit(TextAction.INSERT, "你好")))
        assertEquals(false, editor.isMarked)
    }

    @Test fun anEmptyMarkEndsIt() {
        val editor = TextEditor(0)
        editor.done(edit(TextAction.MARK, "n"))
        assertEquals(listOf("setComposingText  1", "finishComposingText"), editor.done(edit(TextAction.MARK)))
        assertEquals(false, editor.isMarked)
    }

    @Test fun theAppEndsAMarkOnlyAfterItShowedIt() {
        val editor = TextEditor(4)
        editor.done(edit(TextAction.MARK, "ni"))
        editor.moved(4, -1)
        assertEquals(true, editor.isMarked)
        editor.moved(6, 4)
        editor.moved(0, -1)
        assertEquals(false, editor.isMarked)
    }

    @Test fun theWindowIsShortAndWhole() {
        assertEquals(TextWindow("Hi you", 2, 3), TextWindow.of("Hi you", 3, 2))
        assertEquals(TextWindow("Hi", 2, 2), TextWindow.of("Hi", 9, 7))
        val long = TextWindow.of("a".repeat(5_000), 3_000, 3_000)
        assertEquals(listOf(1_200, 1_000, 1_000), listOf(long.text.length, long.start, long.end))
        val all = TextWindow.of("a".repeat(5_000), 0, 5_000)
        assertEquals(listOf(2_000, 0, 2_000), listOf(all.text.length, all.start, all.end))
        // The cut goes through an emoji, which leaves half of it on each side.
        val cut = TextWindow.of("📱" + "a".repeat(999), 1_001, 1_001)
        assertEquals("\uFFFD" + "a".repeat(999), cut.text)
        assertEquals("📱", TextWindow.of("📱", 2, 2).text)
    }

    @Test fun knowsAPasswordAndAnAppThatWantsKeysOnly() {
        assertEquals(TextKind.NONE, MirrorKeyboard.kind(InputType.TYPE_NULL))
        assertEquals(TextKind.TEXT, MirrorKeyboard.kind(InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI))
        assertEquals(TextKind.PASSWORD, MirrorKeyboard.kind(InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD))
        assertEquals(TextKind.PASSWORD, MirrorKeyboard.kind(InputType.TYPE_CLASS_NUMBER or InputType.TYPE_NUMBER_VARIATION_PASSWORD))
        assertEquals(TextKind.TEXT, MirrorKeyboard.kind(InputType.TYPE_CLASS_PHONE))
    }
}
