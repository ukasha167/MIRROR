package dev.mirror.helper;

import java.util.ArrayList;
import java.util.List;

/**
 * Keeps the first video of a new session until the Mac opens its video connection.
 *
 * The encoder starts before that connection can exist. Without this buffer the Mac would have to
 * wait for a second key frame.
 */
final class StartBuffer {
    private static final int LIMIT_BYTES = 2 * 1024 * 1024;

    private final List<byte[]> frames = new ArrayList<>();
    private int bytes;
    private boolean closed;

    void frame(byte[] message, boolean keyFrame) {
        if (closed) return;
        if (keyFrame) clear();
        else if (frames.isEmpty()) return;
        if (bytes + message.length > LIMIT_BYTES) {
            // The Mac is late. It gets a fresh key frame instead.
            clear();
            return;
        }
        frames.add(message);
        bytes += message.length;
    }

    /** Moves the frames to the queue and ends the buffer. False when the queue needs a new key frame. */
    boolean moveTo(VideoQueue queue) {
        boolean usable = !frames.isEmpty();
        for (int i = 0; i < frames.size(); i++) queue.frame(frames.get(i), i == 0);
        clear();
        closed = true;
        return usable;
    }

    private void clear() {
        frames.clear();
        bytes = 0;
    }
}
