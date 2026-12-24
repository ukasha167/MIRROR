package dev.mirror.helper;

/** The clock and one-shot timers. Tests replace it with a clock they move by hand. */
interface Timers {
    /** Milliseconds that stop while the phone sleeps, so a sleeping phone does not count as a silent Mac. */
    long nowMs();

    /** Runs the task once. The task must not block: all tasks share one thread. */
    Timer after(long delayMs, Runnable task);

    interface Timer {
        void cancel();
    }
}
