package dev.mirror.companion.share

import android.annotation.SuppressLint
import android.app.Activity
import android.content.ClipData
import android.graphics.Canvas
import android.graphics.Point
import android.net.Uri
import android.os.Bundle
import android.provider.OpenableColumns
import android.view.DragAndDropPermissions
import android.view.DragEvent
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import dev.mirror.link.LinkMessages.DragStep
import java.util.UUID
import kotlin.concurrent.thread

/**
 * The corner of a display, 2 x 2 pixels. The Mac's touch here starts a real drag of Android with the Mac's files,
 * and then moves on over the app. A drag of an app that the Mac wants ends here.
 *
 * An activity and not an overlay: only an activity may ask for the right to read what an app dropped.
 */
class CornerActivity : Activity() {
    private var next: ShareLink.PreparedDrag? = null
    private var own: ShareLink.PreparedDrag? = null
    private var permission: DragAndDropPermissions? = null
    private var displayId = -1

    @SuppressLint("ClickableViewAccessibility") // Nobody can see it or press it.
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        displayId = display?.displayId ?: -1
        // On the phone's own screen it has no business. Android moves tasks there when a display closes.
        if (displayId <= 0) return finishAndRemoveTask()
        val corner = View(this)
        corner.importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
        corner.setOnTouchListener { _, event ->
            if (event.actionMasked == MotionEvent.ACTION_DOWN) start(corner)
            true
        }
        corner.setOnDragListener { _, event -> if (own != null) ownDrag(event) else appDrag(event) }
        setContentView(corner)
        window.setDecorFitsSystemWindows(false)
        window.addFlags(WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
            WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS)
        // The helper places the task beyond the edge but for this corner.
        window.setGravity(Gravity.BOTTOM or Gravity.RIGHT)
        window.setLayout(SIDE, SIDE)
        ShareLink.opened(displayId, this)
    }

    override fun onDestroy() {
        ShareLink.closed(displayId, this)
        permission?.release()
        super.onDestroy()
    }

    // From the Mac

    fun prepare(drag: ShareLink.PreparedDrag) {
        next = drag
        ShareLink.step(drag.id, DragStep.READY)
    }

    private fun start(corner: View) {
        val drag = next ?: return
        next = null
        if (drag.files.isEmpty()) return ShareLink.step(drag.id, DragStep.FAILED)
        val clip = ClipData(drag.files[0].name, drag.files.map { it.mime }.distinct().toTypedArray(), ClipData.Item(drag.files[0].address))
        drag.files.drop(1).forEach { clip.addItem(ClipData.Item(it.address)) }
        own = drag
        // The Mac draws the picture of the drag, under its own pointer.
        val nothing = object : View.DragShadowBuilder() {
            override fun onProvideShadowMetrics(size: Point, touch: Point) {
                size.set(1, 1)
                touch.set(0, 0)
            }

            override fun onDrawShadow(canvas: Canvas) = Unit
        }
        val isStarted = corner.startDragAndDrop(clip, nothing, null, View.DRAG_FLAG_GLOBAL or View.DRAG_FLAG_GLOBAL_URI_READ)
        if (!isStarted) own = null
        ShareLink.step(drag.id, if (isStarted) DragStep.STARTED else DragStep.FAILED)
    }

    private fun ownDrag(event: DragEvent): Boolean {
        val drag = own ?: return false
        if (event.action == DragEvent.ACTION_DRAG_ENDED) {
            own = null
            ShareLink.step(drag.id, if (event.result) DragStep.ACCEPTED else DragStep.REFUSED)
        }
        // A drop on the corner is no drop on an app.
        return event.action == DragEvent.ACTION_DRAG_STARTED
    }

    // From an app

    private fun appDrag(event: DragEvent): Boolean {
        when (event.action) {
            DragEvent.ACTION_DRAG_STARTED -> ShareLink.phoneDrag(displayId, true)
            DragEvent.ACTION_DRAG_ENDED -> ShareLink.phoneDrag(displayId, false)
            DragEvent.ACTION_DROP -> take(event)
        }
        return true
    }

    private fun take(event: DragEvent) {
        val clip = event.clipData ?: return ShareLink.dragTaken(displayId, "", emptyMap())
        permission?.release()
        permission = requestDragAndDropPermissions(event)
        val items = List(clip.itemCount) { clip.getItemAt(it) }
        val text = items.mapNotNull { item -> item.text ?: item.uri?.takeIf { it.scheme != "content" }?.toString() }.joinToString("\n")
        val files = items.mapNotNull { it.uri }.filter { it.scheme == "content" }.take(MOST)
        // Another app answers, and may take its time.
        thread(name = "drop") { ShareLink.dragTaken(displayId, text, files.associateBy { describe(it) }) }
    }

    private fun describe(address: Uri): SharedFile {
        var name = ""
        var size = SharedFile.UNKNOWN_SIZE
        var mime = ""
        try {
            mime = contentResolver.getType(address).orEmpty()
            contentResolver.query(address, arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE), null, null, null)?.use {
                if (it.moveToFirst()) {
                    val names = it.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    val sizes = it.getColumnIndex(OpenableColumns.SIZE)
                    if (names >= 0) name = it.getString(names).orEmpty()
                    if (sizes >= 0 && !it.isNull(sizes)) size = it.getLong(sizes)
                }
            }
        } catch (e: RuntimeException) {
            android.util.Log.w("MirrorShare", "A dropped file has no name", e)
        }
        return SharedFile(UUID.randomUUID(), name, mime, size)
    }

    private companion object {
        const val SIDE = 2
        const val MOST = 100
    }
}
