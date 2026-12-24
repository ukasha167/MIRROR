package dev.mirror.helper;

import java.util.ArrayList;
import java.util.List;

/** A clock that moves only when a test says so. */
final class FakeTimers implements Timers {
    private static final class Task {
        final long at;
        final Runnable body;

        Task(long at, Runnable body) {
            this.at = at;
            this.body = body;
        }
    }

    private final List<Task> tasks = new ArrayList<>();
    private long now = 1_000;

    @Override
    public long nowMs() {
        return now;
    }

    @Override
    public Timer after(long delayMs, Runnable body) {
        Task task = new Task(now + delayMs, body);
        tasks.add(task);
        return () -> tasks.remove(task);
    }

    int pending() {
        return tasks.size();
    }

    /** Runs what is due on the way, in order. */
    void advance(long ms) {
        long end = now + ms;
        while (true) {
            Task next = null;
            for (Task task : tasks) {
                if (task.at <= end && (next == null || task.at < next.at)) next = task;
            }
            if (next == null) break;
            tasks.remove(next);
            now = Math.max(now, next.at);
            next.body.run();
        }
        now = end;
    }
}
