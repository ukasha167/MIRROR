package dev.mirror.helper;

import dev.mirror.link.LinkMessages.AudioCodec;
import dev.mirror.link.LinkMessages.AudioConfig;
import dev.mirror.link.LinkMessages.AudioPacket;
import java.util.concurrent.Executor;

/**
 * The sound of a session. It comes from the device that is in use: the one touched last.
 *
 * <pre>
 * MAC    from the start. Also after a click, a key or a scroll in the window, and when the phone gets locked.
 * PHONE  after a touch on the phone's own screen while it is unlocked. The app that the Mac shows is
 *        paused, and stays silent on the phone if it cannot be paused.
 * </pre>
 *
 * When the Mac goes away, what it played is paused: the phone must not start to play out loud by itself.
 *
 * The session is its lock, and holds it during each call, except front(). Calls into Android run on the
 * worker without the lock.
 */
final class SessionSound implements SessionScreen.Listener {
    /** Two moves are at least this far apart. A touch on a locked phone is also looked at again after this time. */
    static final long REST_MS = 500;
    /** Somebody who opens the paused app on the phone within this time wants it to go on. */
    static final long RETURN_MS = 10_000;
    /** The new rule about who is silent holds after this time. A player that starts earlier may stay silent. */
    static final long RULE_MS = 300;
    private static final Runnable NOTHING = () -> {};

    private final Object lock;
    private final AudioCodec codec;
    private final PhoneSound phone;
    private final Executor worker;
    private final Timers timers;
    /** A finger is on the phone, locked or not. */
    private final Runnable touched;
    private final SilenceFilter silence = new SilenceFilter();
    private Child child;
    private AudioQueue queue;
    private byte[] config;
    private boolean onPhone;
    /** The same, but without the rest between two moves of the sound. */
    private volatile boolean phoneUsed;
    private boolean ended;
    private long movedMs;
    /** The app that the Mac shows, or "" for Home. */
    private String front = "";
    /** The app that paused when the phone took over. */
    private String paused = "";
    private long pausedMs;
    private Timers.Timer later;
    private Runnable stopTouch = NOTHING;
    private Runnable stopLock = NOTHING;

    SessionSound(Object lock, AudioCodec codec, PhoneSound phone, Executor worker, Timers timers, Runnable touched) {
        this.lock = lock;
        this.codec = codec;
        this.phone = phone;
        this.worker = worker;
        this.timers = timers;
        this.touched = touched;
    }

    // What the Mac hears

    void config(AudioCodec sent, byte[] setup) {
        boolean none = sent == AudioCodec.NONE;
        config = Frames.of(new AudioConfig(sent, none ? 0 : ScrcpyAudioReader.SAMPLE_RATE,
            none ? 0 : ScrcpyAudioReader.CHANNELS, setup));
        if (queue != null) queue.config(config);
    }

    void packet(long timeUs, byte[] data) {
        // While the phone plays, only an app that has to stay silent is recorded.
        if (onPhone || queue == null) return;
        // Only PCM shows whether it is silent.
        if (codec == AudioCodec.PCM && !silence.passes(data)) return;
        queue.packet(Frames.of(new AudioPacket(timeUs, data)));
    }

    /** Null when the session has no sound. */
    AudioQueue attach(Runnable onClose) {
        if (codec == AudioCodec.NONE) return null;
        close();
        queue = new AudioQueue(timers, onClose);
        if (config != null) queue.config(config);
        return queue;
    }

    void detach(AudioQueue old) {
        if (queue == old) queue = null;
    }

    void close() {
        if (queue != null) queue.close();
        queue = null;
    }

    // Who plays it

    /** The display exists. */
    void open(Child newChild) {
        child = newChild;
        if (codec == AudioCodec.NONE) return;
        run("The sound stays on the Mac", () -> {
            if (!phone.canSwitch()) return;
            Runnable stop = phone.watchLock(() -> run("No look at the lock", this::lockChanged));
            synchronized (lock) {
                if (!ended) {
                    stopLock = stop;
                    awaitTouch();
                    return;
                }
            }
            stop.run();
        });
    }

    /** Somebody works in the Mac's window. */
    void macUsed() {
        phoneUsed = false;
        if (!onPhone || ended || later != null) return;
        long rest = movedMs + REST_MS - timers.nowMs();
        if (rest <= 0) toMac();
        else later = timers.after(rest, () -> {
            synchronized (lock) {
                later = null;
                if (onPhone && !ended) toMac();
            }
        });
    }

    /** Nobody listens on the Mac. */
    void unheard() {
        if (codec != AudioCodec.NONE && !onPhone) run("The phone plays on", () -> phone.pause(null));
    }

    /** Before the child stops: from then on the phone plays everything. */
    void end() {
        close();
        if (ended) return;
        ended = true;
        if (later != null) later.cancel();
        Runnable touch = stopTouch;
        Runnable watch = stopLock;
        boolean pauses = child != null && codec != AudioCodec.NONE && !onPhone;
        worker.execute(() -> {
            SessionScreen.guarded("Still waiting for a touch", touch::run);
            SessionScreen.guarded("Still watching the lock", watch::run);
            if (pauses) SessionScreen.guarded("The phone plays on", () -> phone.pause(null));
        });
    }

    /** Another app is in front of the Mac's display. Comes without the lock, as the two below. */
    @Override
    public void front(String app) {
        synchronized (lock) {
            front = app;
            if (!onPhone || ended) return;
        }
        // The one before may play again: it has left the display, for the phone's own screen perhaps.
        int[] silent = uids(app);
        synchronized (lock) {
            if (onPhone && !ended) child.send(ControlMessages.setSoundOnPhone(true, silent));
        }
    }

    @Override
    public boolean isPhoneUsed() {
        return phoneUsed;
    }

    @Override
    public void movedToPhone(String app) {
        synchronized (lock) {
            boolean goesOn = onPhone && !ended && paused.equals(app) && timers.nowMs() - pausedMs <= RETURN_MS;
            paused = "";
            if (!onPhone || ended) return;
            // Said here, because the news about what is in front now may come later.
            if (front.equals(app)) front = "";
            child.send(ControlMessages.setSoundOnPhone(true));
            if (!goesOn) return;
        }
        timers.after(RULE_MS, () -> run("The player stays paused", () -> phone.play(app)));
    }

    private void toMac() {
        onPhone = false;
        movedMs = timers.nowMs();
        child.send(ControlMessages.setSoundOnPhone(false));
        later(REST_MS);
    }

    private void toPhone() {
        touched.run();
        String app;
        synchronized (lock) {
            app = front;
        }
        boolean isLocked = phone.isLocked();
        int[] silent = isLocked ? new int[0] : uids(app);
        synchronized (lock) {
            if (ended) return;
            phoneUsed = !isLocked;
            if (onPhone) return;
            if (isLocked) {
                later(REST_MS);
                return;
            }
            onPhone = true;
            movedMs = timers.nowMs();
            child.send(ControlMessages.setSoundOnPhone(true, silent));
        }
        if (app.isEmpty() || !phone.pause(app)) return;
        synchronized (lock) {
            paused = app;
            pausedMs = timers.nowMs();
        }
    }

    private void lockChanged() {
        if (!phone.isLocked()) return;
        synchronized (lock) {
            macUsed();
        }
    }

    /** Waits for a touch again after this time. */
    private void later(long ms) {
        timers.after(ms, () -> run("No news about touches", () -> {
            synchronized (lock) {
                if (!ended && !onPhone) awaitTouch();
            }
        }));
    }

    private void awaitTouch() {
        stopTouch.run();
        stopTouch = phone.awaitTouch(() -> run("The sound stays on the Mac", this::toPhone));
    }

    private int[] uids(String app) {
        if (app.isEmpty()) return new int[0];
        try {
            return new int[] {phone.uid(app)};
        } catch (RuntimeException e) {
            Trace.log("An app cannot be kept silent", e);
            return new int[0];
        }
    }

    private void run(String problem, SessionScreen.Work work) {
        worker.execute(() -> SessionScreen.guarded(problem, work));
    }
}
