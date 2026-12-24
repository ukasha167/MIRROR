package dev.mirror.companion.home

/** Asks the Mac to open an app in a window of its own. The link to the Mac provides it. */
fun interface NewWindow {
    /** False when the request could not be sent. Home then tells the user. */
    fun open(app: AppId): Boolean

    companion object {
        /** Set while a Mac that can do this is connected. */
        @Volatile var link: NewWindow? = null
    }
}
