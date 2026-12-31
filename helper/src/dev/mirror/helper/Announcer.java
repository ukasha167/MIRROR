package dev.mirror.helper;

import java.util.concurrent.Executor;

/**
 * Keeps the helper announced in the local network while it runs. The Android app does the announcing, and Android may
 * end that app at any time. Then this asks again, each time after a longer pause.
 */
final class Announcer {
    interface App {
        /** Starts the app if needed. `died` runs once, on any thread, when it has ended. */
        void announce(int port, Runnable died);
    }

    static final long FIRST_PAUSE_MS = 2_000;
    static final long LONGEST_PAUSE_MS = 30 * 60_000;
    /** An app that lived this long did not end because of the announcement. */
    static final long HEALTHY_MS = 60 * 60_000;

    private final App app;
    private final int port;
    private final Executor worker;
    private final Timers timers;
    /** The app runs, perhaps for the first time since it ended. */
    private final Runnable announced;
    /** Only used on the worker. */
    private long pauseMs = FIRST_PAUSE_MS;

    Announcer(App app, int port, Executor worker, Timers timers, Runnable announced) {
        this.app = app;
        this.port = port;
        this.worker = worker;
        this.timers = timers;
        this.announced = announced;
    }

    void start() {
        worker.execute(this::announce);
    }

    private void announce() {
        long start = timers.nowMs();
        try {
            app.announce(port, () -> worker.execute(() -> again(start)));
            announced.run();
        } catch (UnsupportedOperationException e) {
            // No app, or one from before this existed. The Mac installs a new one over the cable, and starts the helper again.
            Trace.log("Mirror is not announced in the network", e);
        } catch (RuntimeException e) {
            Trace.log("Mirror could not be announced in the network", e);
            again(start);
        }
    }

    private void again(long start) {
        if (timers.nowMs() - start >= HEALTHY_MS) pauseMs = FIRST_PAUSE_MS;
        timers.after(pauseMs, () -> worker.execute(this::announce));
        pauseMs = Math.min(pauseMs * 2, LONGEST_PAUSE_MS);
    }
}
