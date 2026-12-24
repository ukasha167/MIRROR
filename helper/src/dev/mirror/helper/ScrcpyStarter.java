package dev.mirror.helper;

import java.util.HashSet;
import java.util.Set;

/** Starts scrcpy-server processes and knows which ones still run. */
final class ScrcpyStarter implements Child.Starter {
    private final HelperFiles files;
    private final Timers timers;
    private final Set<ScrcpyChild> running = new HashSet<>();

    ScrcpyStarter(HelperFiles files, Timers timers) {
        this.files = files;
        this.timers = timers;
    }

    @Override
    public Child start(SessionRequest request, ChildListener listener) {
        ScrcpyChild[] self = new ScrcpyChild[1];
        self[0] = new ScrcpyChild(files, timers, request, listener, () -> exited(self[0]));
        synchronized (this) {
            running.add(self[0]);
        }
        self[0].start();
        return self[0];
    }

    /** Waits for the processes to exit after their sessions ended, then kills the rest. */
    synchronized void awaitExit(long waitMs) throws InterruptedException {
        long limit = timers.nowMs() + waitMs;
        for (long left = waitMs; !running.isEmpty() && left > 0; left = limit - timers.nowMs()) wait(left);
        for (ScrcpyChild child : running) child.kill();
    }

    private synchronized void exited(ScrcpyChild child) {
        running.remove(child);
        notifyAll();
    }
}
