package dev.mirror.helper;

import dev.mirror.link.LinkMessages.LinkReport;
import dev.mirror.link.LinkMessages.VideoConfig;
import dev.mirror.link.LinkMessages.VideoFrame;

/** The video half of a session. The session is its lock, and holds it during each call. */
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
    private boolean paused;
    private int width;
    private int height;
    private byte[] config;

    SessionVideo(Object lock, SessionRequest request, Timers timers) {
        this.lock = lock;
        this.request = request;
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
    }

    void frame(byte[] message, boolean keyFrame) {
        if (!attachedOnce) startBuffer.frame(message, keyFrame);
        if (keyFrame && next != null) {
            if (current != null) current.close();
            current = next;
            next = null;
        }
        if (current != null && !paused) current.frame(message, keyFrame);
    }

    /** A new connection starts unpaused. */
    void attach(VideoQueue queue) {
        paused = false;
        if (config != null) queue.config(config);
        if (!attachedOnce) {
            attachedOnce = true;
            current = queue;
            // Without a frame yet, the encoder's first one is a key frame anyway.
            if (!startBuffer.moveTo(queue) && config != null) requestKeyFrame();
        } else {
            if (next != null) next.close();
            next = queue;
            requestKeyFrame();
        }
        scheduleReport();
    }

    /** The connection of this queue closed. */
    void detach(VideoQueue queue) {
        if (current == queue) current = null;
        if (next == queue) next = null;
        scheduleReport();
    }

    void requestKeyFrame() {
        child.send(ControlMessages.requestKeyFrame());
    }

    /**
     * scrcpy-server cannot pause its encoder, so a paused session only saves the network. The
     * frames after a pause need a new key frame.
     */
    void pause(boolean newPaused) {
        boolean continues = paused && !newPaused;
        paused = newPaused;
        if (continues) requestKeyFrame();
        scheduleReport();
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
        synchronized (lock) {
            if (report == null) return;
            report = null;
            link = reportLink;
            queue = current != null ? current : next;
            scheduleReport();
        }
        if (link == null || queue == null) return;
        queue.check();
        VideoQueue.Report state = queue.report();
        link.send(new LinkReport(state.queuedBytes, (int) Math.min(0xffff, state.oldestMs), state.droppedFrames,
            request.bitRate));
    }
}
