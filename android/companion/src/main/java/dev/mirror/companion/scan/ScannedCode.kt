package dev.mirror.companion.scan

/**
 * A code from the Mac's window, `WIFI:T:ADB;S:mirror-AbCdEfGh;P:16 letters;;`. Android's own scanner reads the same one.
 * The name may be seen by anybody in the network. The password goes only to a Mac that asks for this name over adb.
 */
data class ScannedCode(val name: String, val password: String) {
    companion object {
        private val FORM = Regex("WIFI:T:ADB;S:(mirror-[A-Za-z0-9]{8});P:([A-Za-z0-9]{16});;")

        /** Null for every other code. */
        fun read(text: String): ScannedCode? = FORM.matchEntire(text)?.let { ScannedCode(it.groupValues[1], it.groupValues[2]) }
    }
}

/** The code that the user scanned last. It is of use for as long as the Mac may show it. */
class CodeKeeper(private val now: () -> Long) {
    private var code: ScannedCode? = null
    private var until = 0L

    @Synchronized
    fun keep(code: ScannedCode) {
        this.code = code
        until = now() + LIFE_MS
    }

    @Synchronized
    fun forget() {
        code = null
    }

    @Synchronized
    fun password(name: String?): String? = code?.takeIf { it.name == name && now() < until }?.password

    companion object {
        const val LIFE_MS = 2 * 60_000L
    }
}
