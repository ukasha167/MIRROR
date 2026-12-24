package dev.mirror.helper;

import java.util.ArrayDeque;

/** Messages that must all arrive, in order. Full means that the other side stopped reading. */
final class MessageQueue implements SendQueue {
    private final int limitBytes;
    private final ArrayDeque<byte[]> waiting = new ArrayDeque<>();
    private int bytes;
    private boolean finishing;
    private boolean closed;

    MessageQueue(int limitBytes) {
        this.limitBytes = limitBytes;
    }

    /** False when the queue is full or closed. */
    synchronized boolean offer(byte[] message) {
        if (closed || finishing || bytes + message.length > limitBytes) return false;
        waiting.add(message);
        bytes += message.length;
        notifyAll();
        return true;
    }

    /** Closes the queue after what waits is written. */
    synchronized void finish() {
        finishing = true;
        notifyAll();
    }

    @Override
    public synchronized byte[] take() throws InterruptedException {
        while (!closed && !finishing && waiting.isEmpty()) wait();
        if (closed || waiting.isEmpty()) return null;
        byte[] next = waiting.remove();
        bytes -= next.length;
        return next;
    }

    @Override
    public void written() {}

    @Override
    public synchronized void close() {
        closed = true;
        waiting.clear();
        notifyAll();
    }
}
