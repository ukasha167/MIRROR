package dev.mirror.companion.announce

/** What is announced now. Holds no Android class, so tests need no phone. */
class Announcement(private val board: Board) {
    interface Board {
        fun show(port: Int)
        fun takeBack()
    }

    private var helper: Any? = null
    private var port = 0

    /** Android may tell about the end of an old helper after the new one has called. */
    @Synchronized
    fun begin(helper: Any, port: Int): Boolean {
        if (port !in 1..65535) return false
        this.helper = helper
        if (this.port == port) return true
        if (this.port != 0) board.takeBack()
        this.port = port
        board.show(port)
        return true
    }

    @Synchronized
    fun end(helper: Any) {
        if (this.helper !== helper) return
        this.helper = null
        port = 0
        board.takeBack()
    }

    /** Android refused. The same port may be tried again. */
    @Synchronized
    fun failed() {
        port = 0
    }
}
