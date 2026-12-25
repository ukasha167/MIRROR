package dev.mirror.companion.home

import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEvent
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.isAltPressed
import androidx.compose.ui.input.key.isCtrlPressed
import androidx.compose.ui.input.key.isMetaPressed
import androidx.compose.ui.input.key.isShiftPressed
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.key.utf16CodePoint

/**
 * The keyboard on Home: arrows, Enter, Escape, Menu or Shift+F10 for the menu, Ctrl+arrows to
 * move the icon, Page Up and Page Down. A letter or a number starts a search.
 */
class HomeKeys(private val state: HomeState, private val actions: HomeActions) {

    /** True when the key was for Home. [showPage] brings a page on screen, [grabFocus] takes the keyboard. */
    fun onKey(event: KeyEvent, page: Int, rtl: Boolean, showPage: (Int) -> Unit, grabFocus: () -> Unit): Boolean {
        if (event.type != KeyEventType.KeyDown) return false
        if (event.key == Key.Escape) return state.closeOne()
        if (state.query != null) return onSearchKey(event) || type(event)
        val step = stepOf(event.key, rtl)
        when {
            step != null && event.isCtrlPressed -> moveItem(step, showPage)
            step != null -> moveCursor(step, page, showPage)
            event.key == Key.PageDown -> showPage(page + 1)
            event.key == Key.PageUp -> showPage(page - 1)
            state.cursor != null && (event.key == Key.Enter || event.key == Key.NumPadEnter) -> actions.openCursor()
            event.key == Key.Menu || event.key == Key.F10 && event.isShiftPressed -> actions.menuAtCursor()
            else -> return type(event)
        }
        grabFocus()
        return true
    }

    fun onSearchKey(event: KeyEvent): Boolean {
        if (event.type != KeyEventType.KeyDown) return false
        when (event.key) {
            Key.Enter, Key.NumPadEnter -> actions.openResult()
            Key.DirectionDown -> state.selectResult(state.layout.columns)
            Key.DirectionUp -> state.selectResult(-state.layout.columns)
            Key.Tab -> state.selectResult(if (event.isShiftPressed) -1 else 1)
            Key.Escape -> state.closeOne()
            else -> return false
        }
        return true
    }

    /** Also takes the letters typed before the search field has the keyboard. */
    private fun type(event: KeyEvent): Boolean {
        if (event.isCtrlPressed || event.isMetaPressed || event.isAltPressed) return false
        val code = event.utf16CodePoint
        if (!Character.isLetterOrDigit(code)) return false
        state.search(state.query.orEmpty() + String(Character.toChars(code)))
        return true
    }

    private fun stepOf(key: Key, rtl: Boolean): Step? = when (key) {
        Key.DirectionLeft -> if (rtl) Step.End else Step.Start
        Key.DirectionRight -> if (rtl) Step.Start else Step.End
        Key.DirectionUp -> Step.Up
        Key.DirectionDown -> Step.Down
        else -> null
    }

    private fun moveCursor(step: Step, page: Int, showPage: (Int) -> Unit) {
        val folder = state.folder
        if (folder != null) {
            state.cursor = stepInFolder(state.cursor, step, folder.apps.size, folderColumns(state.layout))
            return
        }
        val layout = state.layout
        val field = CursorField(state.order.grid.size, state.order.dock.size, layout.columns, layout.pageSize, page)
        show(field.step(state.cursor, step), showPage)
    }

    private fun moveItem(step: Step, showPage: (Int) -> Unit) {
        val cursor = state.cursor?.takeIf { it.area != Area.Folder } ?: return
        val item = state.order.list(cursor.area).getOrNull(cursor.index) ?: return
        val by = when (step) {
            Step.Start -> -1
            Step.End -> 1
            Step.Up -> -state.layout.columns
            Step.Down -> state.layout.columns
        }
        state.change { it.nudge(item.key, by) }
        show(state.order.spotOf(item.key)?.let { Cursor(it.area, it.index) }, showPage)
    }

    private fun show(cursor: Cursor?, showPage: (Int) -> Unit) {
        state.cursor = cursor
        if (cursor?.area == Area.Grid) showPage(cursor.index / state.layout.pageSize)
    }
}

fun folderColumns(layout: HomeLayout): Int = if (layout.columns >= 6) 4 else 3
