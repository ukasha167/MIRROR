package dev.mirror.helper;

/** What waits to be written to one connection. QueueWriter empties it. */
interface SendQueue {
    /** Waits for the next bytes to write. Null when the queue is closed. */
    byte[] take() throws InterruptedException;

    /** The bytes from the last take() are written. */
    void written();

    /** Drops what waits and wakes the writer. */
    void close();
}
