package dev.mirror.helper;

import java.util.ArrayDeque;

/** Sound on its way to one connection. Old packets are dropped, so the sound stays in step with the picture. */
final class AudioQueue implements SendQueue {
    static final long OLDEST_MS = 250;

    private static final class Packet {
        final byte[] message;
        final long sinceMs;

        Packet(byte[] message, long sinceMs) {
            this.message = message;
            this.sinceMs = sinceMs;
        }
    }

    private final Timers clock;
    private final Runnable onClose;
    private final ArrayDeque<Packet> waiting = new ArrayDeque<>();
    /** Goes out before the next packet. */
    private byte[] config;
    private boolean closed;

    /** onClose runs once, without the queue's lock. */
    AudioQueue(Timers clock, Runnable onClose) {
        this.clock = clock;
        this.onClose = onClose;
    }

    synchronized void config(byte[] message) {
        config = message;
        waiting.clear();
        notifyAll();
    }

    synchronized void packet(byte[] message) {
        if (closed) return;
        long now = clock.nowMs();
        while (!waiting.isEmpty() && now - waiting.peek().sinceMs > OLDEST_MS) waiting.remove();
        waiting.add(new Packet(message, now));
        notifyAll();
    }

    @Override
    public synchronized byte[] take() throws InterruptedException {
        while (!closed && config == null && waiting.isEmpty()) wait();
        if (closed) return null;
        if (config != null) {
            byte[] message = config;
            config = null;
            return message;
        }
        return waiting.remove().message;
    }

    @Override
    public void written() {}

    @Override
    public void close() {
        synchronized (this) {
            if (closed) return;
            closed = true;
            waiting.clear();
            notifyAll();
        }
        onClose.run();
    }
}
