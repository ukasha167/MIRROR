package dev.mirror.helper;

import dev.mirror.link.LinkMessage;
import dev.mirror.link.LinkMessages.PhoneStatus;
import dev.mirror.link.LinkMessages.PhoneStyle;
import java.util.List;
import java.util.concurrent.Executor;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.function.Consumer;

/**
 * Tells the Mac about the battery, the signals, the clock, the look of the bars and the wallpaper. Android has no event for the signals that a
 * program without a Context can get, so this reads them once a minute while the session is open.
 */
final class SessionStatus {
    static final long EVERY_MS = 60_000;

    private final PhoneData data;
    private final Timers timers;
    private final Executor worker;
    private final Consumer<List<LinkMessage>> send;
    private final AtomicBoolean waits = new AtomicBoolean();
    /** Reading it is slow, so one answer serves all requests that wait. */
    private final AtomicBoolean asksWallpaper = new AtomicBoolean();
    private volatile boolean ended;
    /** The rest is used on the worker only. */
    private Runnable stopWatching = () -> {};
    private Timers.Timer next;
    private PhoneStatus sent;
    private PhoneStyle sentStyle;

    SessionStatus(PhoneData data, Timers timers, Executor worker, Consumer<List<LinkMessage>> send) {
        this.data = data;
        this.timers = timers;
        this.worker = worker;
        this.send = send;
    }

    void open() {
        run(() -> stopWatching = data.watch(this::read));
        read();
    }

    /** Another connection drives the session, and its Mac knows nothing yet. */
    void resume() {
        run(() -> {
            sent = null;
            sentStyle = null;
        });
        read();
    }

    /** Answers the Mac, which has the wallpaper with the number known. */
    void wallpaper(long known) {
        if (asksWallpaper.getAndSet(true)) return;
        run(() -> {
            asksWallpaper.set(false);
            send.accept(List.of(data.wallpaper(known)));
        });
    }

    void end() {
        ended = true;
        worker.execute(() -> {
            if (next != null) next.cancel();
            stopWatching.run();
        });
    }

    private void read() {
        if (waits.getAndSet(true)) return;
        run(() -> {
            waits.set(false);
            if (next != null) next.cancel();
            next = timers.after(EVERY_MS, this::read);
            PhoneStyle style = data.style();
            if (!style.equals(sentStyle)) send.accept(List.of(style));
            sentStyle = style;
            PhoneStatus status = data.read();
            if (!status.equals(sent)) send.accept(List.of(status));
            sent = status;
        });
    }

    private void run(Runnable work) {
        worker.execute(() -> {
            if (ended) return;
            try {
                work.run();
            } catch (RuntimeException e) {
                Trace.log("No status of the phone", e);
            }
        });
    }
}
