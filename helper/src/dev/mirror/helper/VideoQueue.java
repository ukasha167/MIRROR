package dev.mirror.helper;

import java.util.ArrayDeque;
import java.util.Iterator;

/**
 * Video on its way to one connection.
 *
 * When the oldest waiting frame is over 250 ms old, the link is too slow for the picture. The
 * queue then drops every waiting frame and starts again with a key frame, because the frames
 * after a gap cannot be decoded. It asks for that key frame only when the write in progress has
 * ended: on a dead link a new key frame would only grow old as well.
 */
final class VideoQueue implements SendQueue {
    static final long OLDEST_MS = 250;

    /** What LinkReport tells the Mac. The frame being written counts as queued. */
    static final class Report {
        final long queuedBytes;
        final long oldestMs;
        final long droppedFrames;

        Report(long queuedBytes, long oldestMs, long droppedFrames) {
            this.queuedBytes = queuedBytes;
            this.oldestMs = oldestMs;
            this.droppedFrames = droppedFrames;
        }
    }

    private static final class Entry {
        final byte[] message;
        final boolean config;
        final long sinceMs;

        Entry(byte[] message, boolean config, long sinceMs) {
            this.message = message;
            this.config = config;
            this.sinceMs = sinceMs;
        }
    }

    private final Timers clock;
    private final Runnable requestKeyFrame;
    private final Runnable onClose;
    private final ArrayDeque<Entry> waiting = new ArrayDeque<>();
    private Entry writing;
    private long bytes;
    private long dropped;
    private boolean needsKeyFrame = true;
    private boolean requestWhenWritten;
    private boolean closed;

    /** Both callbacks run without the queue's lock. onClose runs once. */
    VideoQueue(Timers clock, Runnable requestKeyFrame, Runnable onClose) {
        this.clock = clock;
        this.requestKeyFrame = requestKeyFrame;
        this.onClose = onClose;
    }

    /** A VideoConfig message. It is never dropped, but a newer one replaces it after a drop. */
    synchronized void config(byte[] message) {
        add(new Entry(message, true, clock.nowMs()));
    }

    /** A VideoFrame message. */
    void frame(byte[] message, boolean keyFrame) {
        boolean request;
        synchronized (this) {
            if (closed) return;
            if (needsKeyFrame && !keyFrame) {
                dropped++;
                return;
            }
            needsKeyFrame = false;
            add(new Entry(message, false, clock.nowMs()));
            request = dropIfOld();
        }
        if (request) requestKeyFrame.run();
    }

    /** Drops old frames when no new frame arrives to do it. */
    void check() {
        boolean request;
        synchronized (this) {
            request = dropIfOld();
        }
        if (request) requestKeyFrame.run();
    }

    /** droppedFrames counts from the start of the connection. */
    synchronized Report report() {
        long oldest = clock.nowMs();
        if (writing != null) oldest = writing.sinceMs;
        else if (!waiting.isEmpty()) oldest = waiting.peek().sinceMs;
        return new Report(bytes, clock.nowMs() - oldest, dropped);
    }

    @Override
    public synchronized byte[] take() throws InterruptedException {
        while (!closed && waiting.isEmpty()) wait();
        if (closed) return null;
        writing = waiting.remove();
        return writing.message;
    }

    @Override
    public void written() {
        boolean request;
        synchronized (this) {
            if (writing != null) bytes -= writing.message.length;
            writing = null;
            request = requestWhenWritten && !closed;
            requestWhenWritten = false;
        }
        if (request) requestKeyFrame.run();
    }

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

    private void add(Entry entry) {
        if (closed) return;
        waiting.add(entry);
        bytes += entry.message.length;
        notifyAll();
    }

    /** True when the caller has to ask for a key frame now. */
    private boolean dropIfOld() {
        Entry oldest = null;
        for (Entry entry : waiting) {
            if (!entry.config) {
                oldest = entry;
                break;
            }
        }
        if (oldest == null || clock.nowMs() - oldest.sinceMs <= OLDEST_MS) return false;

        Entry lastConfig = null;
        for (Iterator<Entry> all = waiting.iterator(); all.hasNext(); all.remove()) {
            Entry entry = all.next();
            bytes -= entry.message.length;
            if (entry.config) lastConfig = entry;
            else dropped++;
        }
        if (lastConfig != null) add(lastConfig);
        needsKeyFrame = true;
        if (writing == null) return true;
        requestWhenWritten = true;
        return false;
    }
}
