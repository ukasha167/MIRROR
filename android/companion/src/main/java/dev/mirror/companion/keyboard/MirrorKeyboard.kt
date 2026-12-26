package dev.mirror.companion.keyboard

import android.inputmethodservice.InputMethodService
import android.os.Handler
import android.os.Looper
import android.text.InputType
import android.view.Display
import android.view.WindowManager
import android.view.inputmethod.CursorAnchorInfo
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputConnection
import dev.mirror.link.LinkMessage
import dev.mirror.link.LinkMessages.EditText
import dev.mirror.link.LinkMessages.PressKey
import dev.mirror.link.LinkMessages.TextCaret
import dev.mirror.link.LinkMessages.TextField
import dev.mirror.link.LinkMessages.TextKind
import kotlin.math.roundToInt

/**
 * A keyboard that shows nothing. The Mac's text input types through it, and it tells the Mac about the text field:
 * the text around the caret and where the caret is.
 *
 * It must never keep the user from typing on the phone. So it selects the keyboard before it when no helper holds
 * it, and when a text field opens on the phone's own screen.
 */
class MirrorKeyboard : InputMethodService() {
    private val main = Handler(Looper.getMainLooper())
    private val report = Runnable { report() }
    private val sayNone = Runnable { say(NO_FIELD) }
    private var kind = TextKind.NONE
    private var editor = TextEditor(-1)
    private var sent: LinkMessage? = null
    private var sentCaret: TextCaret? = null

    val canType: Boolean get() = kind != TextKind.NONE && currentInputConnection != null

    override fun onCreate() {
        super.onCreate()
        KeyboardLink.use(this)
    }

    override fun onDestroy() {
        KeyboardLink.release(this)
        main.removeCallbacks(report)
        main.removeCallbacks(sayNone)
        if (sent != null && sent != NO_FIELD) say(NO_FIELD)
        super.onDestroy()
    }

    // Nothing on the screen

    override fun onEvaluateInputViewShown(): Boolean {
        super.onEvaluateInputViewShown()
        return false
    }

    override fun onEvaluateFullscreenMode() = false

    override fun onShowInputRequested(flags: Int, configChange: Boolean) = false

    // The text field

    override fun onStartInput(info: EditorInfo, restarting: Boolean) {
        super.onStartInput(info, restarting)
        kind = kind(info.inputType)
        if (!KeyboardLink.isHeld || displayId() == Display.DEFAULT_DISPLAY && kind != TextKind.NONE) {
            // Android is still in the middle of the start.
            main.post { leave() }
            return
        }
        main.removeCallbacks(sayNone)
        if (kind == TextKind.NONE) {
            say(NO_FIELD)
            return
        }
        field += 1
        editor = TextEditor(info.initialSelStart)
        sentCaret = null
        report()
        currentInputConnection?.requestCursorUpdates(
            InputConnection.CURSOR_UPDATE_IMMEDIATE or InputConnection.CURSOR_UPDATE_MONITOR,
        )
        KeyboardLink.flush()
    }

    override fun onFinishInput() {
        super.onFinishInput()
        kind = TextKind.NONE
        main.removeCallbacks(report)
        // The next field often follows at once, and the Mac should not leave its own text input for that.
        main.removeCallbacks(sayNone)
        main.postDelayed(sayNone, NONE_MS)
    }

    override fun onUpdateSelection(oldStart: Int, oldEnd: Int, start: Int, end: Int, markedStart: Int, markedEnd: Int) {
        super.onUpdateSelection(oldStart, oldEnd, start, end, markedStart, markedEnd)
        editor.moved(minOf(start, end), markedStart)
        reportSoon()
    }

    override fun onUpdateCursorAnchorInfo(info: CursorAnchorInfo) {
        super.onUpdateCursorAnchorInfo(info)
        val points = floatArrayOf(
            info.insertionMarkerHorizontal, info.insertionMarkerTop,
            info.insertionMarkerHorizontal, info.insertionMarkerBottom,
        )
        if (kind == TextKind.NONE || points.any { it.isNaN() }) return
        info.matrix.mapPoints(points)
        val (x, top, _, bottom) = points.map { it.roundToInt().coerceIn(0, LARGEST) }
        val caret = TextCaret(field, x, top, bottom)
        if (caret == sentCaret) return
        sentCaret = caret
        KeyboardLink.send(displayId(), caret)
    }

    /** Only while [canType]. */
    fun type(message: LinkMessage) {
        val to = currentInputConnection ?: return
        when (message) {
            is EditText -> {
                editor.apply(message, to)
                sequence = message.sequence
            }
            is PressKey -> {
                editor.press(message, to)
                sequence = message.sequence
            }
            else -> return
        }
        reportSoon()
    }

    // News for the Mac

    private fun reportSoon() {
        if (!main.hasCallbacks(report)) main.post(report)
    }

    private fun report() {
        if (kind == TextKind.NONE) return
        currentInputConnection?.let(editor::settle)
        val window = when (kind) {
            TextKind.TEXT -> currentInputConnection?.getSurroundingText(TextWindow.BEFORE, TextWindow.AFTER, 0)
                ?.let { TextWindow.of(it.text, it.selectionStart, it.selectionEnd) } ?: TextWindow.EMPTY
            // A password stays on the phone.
            else -> TextWindow.EMPTY
        }
        say(TextField(field, kind, sequence, window.text, window.start, window.end, editor.isMarked))
    }

    private fun say(news: TextField) {
        if (news == sent) return
        sent = news
        KeyboardLink.send(displayId(), news)
    }

    /** Selects the keyboard that was there before. */
    fun leave() {
        if (switchToPreviousInputMethod() || switchToNextInputMethod(false)) KeyboardLink.left()
    }

    @Suppress("DEPRECATION")
    private fun displayId() = getSystemService(WindowManager::class.java).defaultDisplay.displayId

    companion object {
        private const val NONE_MS = 150L
        private const val LARGEST = 0xffff
        private val NO_FIELD = TextField(0, TextKind.NONE, 0, "", 0, 0, false)
        /** Counts for all keyboards that Android makes, so that no two fields have the same number. */
        private var field = 0L
        /** Of the last message from the Mac that a text field got. */
        private var sequence = 0L

        fun kind(inputType: Int): TextKind {
            val variation = inputType and InputType.TYPE_MASK_VARIATION
            return when (inputType and InputType.TYPE_MASK_CLASS) {
                InputType.TYPE_NULL -> TextKind.NONE
                InputType.TYPE_CLASS_TEXT -> when (variation) {
                    InputType.TYPE_TEXT_VARIATION_PASSWORD, InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD,
                    InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD -> TextKind.PASSWORD
                    else -> TextKind.TEXT
                }
                InputType.TYPE_CLASS_NUMBER ->
                    if (variation == InputType.TYPE_NUMBER_VARIATION_PASSWORD) TextKind.PASSWORD else TextKind.TEXT
                else -> TextKind.TEXT
            }
        }
    }
}
