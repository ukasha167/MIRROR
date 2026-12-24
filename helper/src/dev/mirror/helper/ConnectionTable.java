package dev.mirror.helper;

import java.util.ArrayList;
import java.util.LinkedHashSet;
import java.util.Set;

/** The connections that belong to the paired Mac. */
final class ConnectionTable {
    /** Three for each of 8 sessions, and some for a change of network. */
    static final int LIMIT = 32;

    private final Set<Connection> open = new LinkedHashSet<>();
    private boolean stopping;

    /**
     * False when the connection has to close. A Mac that went to sleep can leave dead control
     * connections, so when the table is full the oldest one without a session makes room.
     */
    synchronized boolean add(Connection connection) {
        if (stopping) return false;
        if (open.size() >= LIMIT) {
            Connection idle = null;
            for (Connection candidate : open) {
                if (candidate.isIdle()) {
                    idle = candidate;
                    break;
                }
            }
            if (idle == null) return false;
            open.remove(idle);
            idle.abort();
        }
        return open.add(connection);
    }

    synchronized void remove(Connection connection) {
        open.remove(connection);
        notifyAll();
    }

    /** Waits until the last messages are out, then closes what is still open. */
    void stop(long waitMs) throws InterruptedException {
        long end = System.nanoTime() / 1_000_000 + waitMs;
        synchronized (this) {
            stopping = true;
            for (Connection connection : new ArrayList<>(open)) connection.sayGoodbye();
            for (long left = waitMs; !open.isEmpty() && left > 0; left = end - System.nanoTime() / 1_000_000) wait(left);
            for (Connection connection : open) connection.abort();
        }
    }
}
