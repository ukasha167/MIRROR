package dev.mirror.helper;

import java.util.concurrent.Executor;
import java.util.concurrent.LinkedBlockingQueue;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;

/**
 * The threads that talk to Android about tasks, for all sessions together. Making a JPEG takes up to
 * 200 ms, so pictures have their own and Home and the other commands do not wait for them. A thread
 * ends after some seconds without work.
 */
final class TaskWorkers {
    private static final long IDLE_S = 10;

    final Executor commands;
    final Executor pictures;

    /** Tests pass what runs a job at once, or when they say so. */
    TaskWorkers(Executor commands, Executor pictures) {
        this.commands = commands;
        this.pictures = pictures;
    }

    TaskWorkers() {
        this(worker("tasks"), worker("pictures"));
    }

    private static Executor worker(String name) {
        ThreadPoolExecutor worker = new ThreadPoolExecutor(1, 1, IDLE_S, TimeUnit.SECONDS, new LinkedBlockingQueue<>(),
            body -> Threads.create(name, body));
        worker.allowCoreThreadTimeOut(true);
        return worker;
    }
}
