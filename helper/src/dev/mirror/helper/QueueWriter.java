package dev.mirror.helper;

import java.io.IOException;
import java.io.OutputStream;

/** Writes a queue to a stream until the queue closes or a write fails. Runs on its own thread. */
final class QueueWriter implements Runnable {
    private final SendQueue queue;
    private final OutputStream out;
    private final Runnable done;

    /** done runs once, on the writer's thread. */
    QueueWriter(SendQueue queue, OutputStream out, Runnable done) {
        this.queue = queue;
        this.out = out;
        this.done = done;
    }

    @Override
    public void run() {
        try {
            for (byte[] next = queue.take(); next != null; next = queue.take()) {
                out.write(next);
                out.flush();
                queue.written();
            }
        } catch (IOException e) {
            // The other side is gone. done ends the connection.
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        } finally {
            queue.close();
            done.run();
        }
    }
}
