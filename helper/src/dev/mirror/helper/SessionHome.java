package dev.mirror.helper;

import dev.mirror.link.LinkMessages.HomeResult;
import java.util.function.Consumer;

/**
 * Mirror Home on one session's display. At most one start runs at a time. Requests that arrive in
 * the meantime become one more start, and only the last start is answered.
 *
 * Every call comes with the session's lock held.
 */
final class SessionHome {
    private final HomeScreen screen;
    private final Consumer<Runnable> beforeCovering;
    private final Consumer<HomeResult> onStarted;
    private int displayId = -1;
    private boolean wanted;
    private boolean running;

    /**
     * beforeCovering runs what it gets at once or a little later, on any thread. onStarted runs without
     * the lock, on another thread. It has to call started() with the lock.
     */
    SessionHome(HomeScreen screen, Consumer<Runnable> beforeCovering, Consumer<HomeResult> onStarted) {
        this.screen = screen;
        this.beforeCovering = beforeCovering;
        this.onStarted = onStarted;
    }

    void request() {
        wanted = true;
        startIfPossible();
    }

    /** The display exists. */
    void open(int id) {
        displayId = id;
        startIfPossible();
    }

    /** A start is over. True when its result is the answer, false when another start follows. */
    boolean started() {
        running = false;
        if (!wanted) return true;
        startIfPossible();
        return false;
    }

    private void startIfPossible() {
        if (!wanted || running || displayId < 0) return;
        wanted = false;
        running = true;
        int display = displayId;
        beforeCovering.accept(() -> screen.open(display, onStarted));
    }
}
