package dev.mirror.helper;

import java.util.concurrent.ScheduledFuture;
import java.util.concurrent.ScheduledThreadPoolExecutor;
import java.util.concurrent.TimeUnit;

/** Real timers. With none pending, the thread sleeps and nothing wakes the phone. */
final class SystemTimers implements Timers {
    private final ScheduledThreadPoolExecutor executor =
        new ScheduledThreadPoolExecutor(1, task -> Threads.create("timers", task));

    SystemTimers() {
        executor.setRemoveOnCancelPolicy(true);
    }

    @Override
    public long nowMs() {
        return System.nanoTime() / 1_000_000;
    }

    @Override
    public Timer after(long delayMs, Runnable task) {
        // The executor would keep an exception to itself.
        Runnable logged = () -> {
            try {
                task.run();
            } catch (RuntimeException e) {
                Trace.log("A timer task failed", e);
            }
        };
        ScheduledFuture<?> future = executor.schedule(logged, delayMs, TimeUnit.MILLISECONDS);
        return () -> future.cancel(false);
    }
}
