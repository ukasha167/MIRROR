package dev.mirror.helper;

import dev.mirror.link.LinkMessages.LinkReport;
import dev.mirror.link.LinkMessages.VideoConfig;
import dev.mirror.link.LinkMessages.VideoFrame;

/**
 * The video half of a session, and the pauses of its picture and sound. The session is its lock,
 * and holds it during each call.
 */
final class SessionVideo {
    static final long REPORT_MS = 1_000;

    private final Object lock;
    private final SessionRequest request;
    private final Timers timers;
    private final StartBuffer startBuffer = new StartBuffer();
    private Child child;
    private ControlLink reportLink;
    private Timers.Timer report;
    /** Shows the picture now. */
    private VideoQueue current;
    /** Replaces the current one at the next key frame. */
    private VideoQueue next;
    private boolean attachedOnce;
    /** The Mac wants no picture. */
    private boolean paused;
    /** Nobody has listened since the Mac went silent. */
    private boolean unheard;
    /** What the child was told last. */
    private boolean childPaused;
    private boolean childMuted;
    /** Frames were left out, so the next ones cannot be decoded without a key frame. */
    private boolean needsKeyFrame;
    private int bitRate;
    private int width;
    private int height;
    private byte[] config;

    SessionVideo(Object lock, SessionRequest request, Timers timers) {
        this.lock = lock;
        this.request = request;
        bitRate = request.bitRate;
        this.timers = timers;
    }

    static byte[] encode(long timeUs, boolean keyFrame, byte[] data) {
        return Session.frame(new VideoFrame(timeUs, keyFrame, data));
    }

    void useChild(Child child) {
        this.child = child;
    }

    boolean hasSize() {
        return width > 0;
    }

    int width() {
        return width;
    }

    int height() {
        return height;
    }

    void size(int newWidth, int newHeight) {
        width = newWidth;
        height = newHeight;
    }

    void config(byte[] parameterSets) {
        config = Session.frame(new VideoConfig(request.videoCodec, width, height, parameterSets));
        if (current != null) current.config(config);
        if (next != null) next.config(config);
        updatePause();
    }

    void frame(byte[] message, boolean keyFrame) {
        if (!attachedOnce) startBuffer.frame(message, keyFrame);
        if (keyFrame && next != null) {
            if (current != null) current.close();
            current = next;
            next = null;
            needsKeyFrame = false;
            current.frame(message, true);
            updatePause();
            return;
        }
        if (current == null || paused) return;
        if (keyFrame) needsKeyFrame = false;
        if (!needsKeyFrame) current.frame(message, keyFrame);
    }

    /** A new connection starts unpaused. */
    void attach(VideoQueue queue) {
        // The end of the child's pause brings a key frame.
        boolean startsAgain = childPaused;
        if (startsAgain) startBuffer.clear();
        paused = false;
        heardAgain();
        if (config != null) queue.config(config);
        if (!attachedOnce) {
            attachedOnce = true;
            current = queue;
            // Without a frame yet, the encoder's first one is a key frame anyway.
            if (!startBuffer.moveTo(queue) && config != null && !startsAgain) requestKeyFrame();
        } else {
            if (next != null) next.close();
            next = queue;
            if (!startsAgain) requestKeyFrame();
        }
        scheduleReport();
    }

    /** The connection of this queue closed. */
    void detach(VideoQueue queue) {
        if (current == queue) current = null;
        if (next == queue) next = null;
        updatePause();
        scheduleReport();
    }

    void requestKeyFrame() {
        // The end of a pause brings one.
        if (!childPaused) child.send(ControlMessages.requestKeyFrame());
    }

    void setBitRate(int bitsPerSecond) {
        if (bitsPerSecond == bitRate) return;
        bitRate = bitsPerSecond;
        child.send(ControlMessages.setVideoBitRate(bitsPerSecond));
    }

    void pause(boolean newPaused) {
        if (paused && !newPaused) needsKeyFrame = true;
        paused = newPaused;
        updatePause();
        scheduleReport();
    }

    /** The Mac is silent: the display stays, its picture and sound stop. */
    void unheard() {
        unheard = true;
        updatePause();
    }

    /** A connection for picture or sound is back. */
    void heardAgain() {
        unheard = false;
        updatePause();
    }

    /**
     * Before its first parameter sets the child has not told its size, and a new connection takes
     * over with a key frame. A pause waits for both. The sound of a paused picture goes on: it stops
     * only when nobody listens.
     */
    private void updatePause() {
        boolean wanted = unheard || (paused && config != null && next == null);
        if (wanted == childPaused && unheard == childMuted) return;
        childPaused = wanted;
        childMuted = unheard;
        child.send(ControlMessages.setCapturePaused(childPaused, childMuted));
    }

    /** The control connection that gets LinkReport once a second, or null. */
    void reportTo(ControlLink link) {
        reportLink = link;
        scheduleReport();
    }

    void closeConnections() {
        if (current != null) current.close();
        if (next != null) next.close();
        current = null;
        next = null;
        reportTo(null);
    }

    private void scheduleReport() {
        boolean wanted = reportLink != null && !paused && (current != null || next != null);
        if (wanted == (report != null)) return;
        if (wanted) {
            report = timers.after(REPORT_MS, this::report);
        } else {
            report.cancel();
            report = null;
        }
    }

    private void report() {
        ControlLink link;
        VideoQueue queue;
        int rate;
        synchronized (lock) {
            if (report == null) return;
            report = null;
            link = reportLink;
            queue = current != null ? current : next;
            rate = bitRate;
            scheduleReport();
        }
        if (link == null || queue == null) return;
        queue.check();
        VideoQueue.Report state = queue.report();
        link.send(new LinkReport(state.queuedBytes, (int) Math.min(0xffff, state.oldestMs), state.droppedFrames,
            rate));
    }
}
