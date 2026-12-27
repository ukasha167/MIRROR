package dev.mirror.helper;

import dev.mirror.link.LinkMessage;
import dev.mirror.link.LinkMessages.AudioCodec;
import dev.mirror.link.LinkMessages.EndReason;
import dev.mirror.link.LinkMessages.ErrorCode;
import dev.mirror.link.LinkMessages.HomeResult;
import dev.mirror.link.LinkMessages.ScrcpyDevice;
import dev.mirror.link.LinkMessages.SessionEnded;
import dev.mirror.link.LinkMessages.SessionOpened;
import java.util.List;
import java.util.function.Consumer;

/**
 * One virtual display and the connections that show it. It outlives its connections.
 *
 * <pre>
 * STARTING  the child starts
 * OPEN      the display exists. With or without a Mac: a Mac that returns within 70 s gets it back.
 * ENDED     the child is stopped
 * </pre>
 *
 * Calls come from connection threads, the child's threads and the timer thread. Everything here
 * runs under the session's lock and never waits for a connection or the child. The callback
 * onEnded runs without the lock.
 */
final class Session implements ChildListener {
    /** Silence after which the connections close, and picture and sound stop. */
    static final long SILENT_MS = 10_000;
    /** Silence after which the display closes. */
    static final long HOLD_MS = 70_000;
    static final long START_MS = 10_000;
    static final long BEAT_MS = 2_000;

    private enum State { STARTING, OPEN, ENDED }

    final SessionRequest request;
    private final Timers timers;
    private final Consumer<Session> onEnded;
    private final SessionVideo video;
    private final SessionSound sound;
    private final SessionHome home;
    final SessionTasks tasks;
    final SessionScreen screen;
    final SessionApps apps;
    final SessionStatus status;
    final SessionControls controls;
    private final SharedKeyboard keyboard;
    private final Share share;
    final SessionKeys keys;
    private State state = State.STARTING;
    private Child child;
    private ControlLink control;
    private boolean resumed;
    private int displayId = -1;
    private long lastHeardMs;
    private Timers.Timer silence, startLimit, beat;

    Session(SessionRequest request, Timers timers, PhoneParts phone, TaskWorkers workers, Consumer<Session> onEnded) {
        this.request = request;
        this.timers = timers;
        this.onEnded = onEnded;
        video = new SessionVideo(this, request, timers);
        keyboard = phone.keyboard;
        share = phone.share;
        keys = new SessionKeys(this, phone.hardKeys, timers, message -> answer(List.of(message)));
        sound = new SessionSound(this, request.audioCodec, phone.sound, workers.commands, timers, keyboard::phoneTouched);
        screen = new SessionScreen(phone.screen, phone.tasks, workers.commands, timers, this::answer, sound);
        tasks = new SessionTasks(phone.tasks, workers, timers, this::answer, screen::expect);
        apps = new SessionApps(phone.apps, workers, tasks::beforeCovering, this::answer);
        status = new SessionStatus(phone.data, timers, workers.pictures, this::answer);
        controls = new SessionControls(phone.controls, workers.commands, this::answer);
        home = new SessionHome(phone.home, tasks::beforeCovering, this::homeStarted);
    }

    synchronized void start(Child.Starter starter, ControlLink first) {
        control = first;
        hear();
        startLimit = timers.after(START_MS, () -> ended("No display within " + START_MS / 1000 + " s."));
        child = starter.start(request, this);
        video.useChild(child);
        beat();
    }

    /** A new control connection takes the session over. False when the session has ended. */
    synchronized boolean resume(ControlLink link) {
        if (state == State.ENDED) return false;
        if (control != null && control != link) control.close();
        control = link;
        resumed = true;
        hear();
        if (state == State.OPEN) {
            sendOpened();
            screen.resume();
            status.resume();
            keyboard.repeat(displayId);
            keys.resume();
        }
        video.reportTo(link);
        return true;
    }

    /** Any message on the session's control connection proves that the Mac is there. */
    synchronized void heard(ControlLink link) {
        if (link != control) return;
        lastHeardMs = timers.nowMs();
        keys.heard();
    }

    /** The connection closed. The session stays. */
    synchronized void lost(ControlLink link) {
        if (link != control) return;
        control = null;
        keys.release();
        screen.back.cancel();
        video.reportTo(null);
    }

    synchronized void sendToChild(ControlLink link, byte[] scrcpyMessage) {
        if (link != control || state == State.ENDED) return;
        if (ControlMessages.showsUse(scrcpyMessage)) macUsed();
        if (ControlMessages.startsApp(scrcpyMessage)) tasks.beforeCovering(() -> child.send(scrcpyMessage));
        else child.send(scrcpyMessage);
    }

    synchronized void requestKeyFrame(ControlLink link) { if (link == control && state != State.ENDED) video.requestKeyFrame(); }
    synchronized void setBitRate(ControlLink link, int bitsPerSecond) { if (isDrivenBy(link)) video.setBitRate(bitsPerSecond); }
    /** The sound goes on. */
    synchronized void pauseVideo(ControlLink link, boolean paused) { if (link == control && state != State.ENDED) video.pause(paused); }

    /** Brings Mirror Home to the front of the display, once there is one. */
    synchronized void openHome(ControlLink link) {
        if (link != control || state == State.ENDED) return;
        macUsed();
        home.request();
    }

    private synchronized void homeStarted(HomeResult result) {
        if (state == State.ENDED || !home.started()) return;
        if (control != null) control.send(result);
    }

    /** True while requests of this connection count. */
    synchronized boolean isDrivenBy(ControlLink link) {
        return link == control && state != State.ENDED;
    }

    /** The same, for a request that shows that somebody works in the window. */
    synchronized boolean isUsedBy(ControlLink link) {
        if (!isDrivenBy(link)) return false;
        macUsed();
        return true;
    }

    private void macUsed() {
        sound.macUsed();
        keyboard.macUsed();
    }

    /** EditText or PressKey, for the text field that is in use. */
    synchronized void type(ControlLink link, LinkMessage message) {
        if (isUsedBy(link)) keyboard.send(message);
    }

    /** The messages stay together on one connection. */
    private synchronized void answer(List<LinkMessage> messages) {
        if (state == State.ENDED || control == null) return;
        for (LinkMessage message : messages) control.send(message);
    }

    /** The queue for a new video connection, or null when the session has ended. */
    synchronized VideoQueue attachVideo(Runnable onClose) {
        if (state == State.ENDED) return null;
        VideoQueue queue = new VideoQueue(timers, this::refreshVideo, onClose);
        video.attach(queue);
        return queue;
    }

    synchronized void detachVideo(VideoQueue queue) { video.detach(queue); }

    /** The queue for a new sound connection, or null when the session has ended or has no sound. */
    synchronized AudioQueue attachAudio(Runnable onClose) {
        if (state == State.ENDED) return null;
        AudioQueue queue = sound.attach(onClose);
        if (queue != null) video.heardAgain();
        return queue;
    }

    synchronized void detachAudio(AudioQueue queue) { sound.detach(queue); }

    void end(EndReason reason) {
        synchronized (this) {
            if (state == State.ENDED) return;
            if (control != null) control.send(new SessionEnded(request.id, reason));
            release();
        }
        onEnded.accept(this);
    }

    // The child's side

    @Override
    public synchronized void displayOpened(int id) {
        displayId = id;
        tasks.open(id);
        openIfReady();
    }

    @Override
    public synchronized void videoSize(int width, int height) {
        video.size(width, height);
        openIfReady();
    }

    @Override
    public synchronized void videoConfig(byte[] parameterSets) {
        if (state != State.ENDED) video.config(parameterSets);
    }

    @Override
    public void videoFrame(long timeUs, boolean keyFrame, byte[] data) {
        byte[] message = SessionVideo.encode(timeUs, keyFrame, data);
        synchronized (this) {
            if (state != State.ENDED) video.frame(message, keyFrame);
        }
    }

    @Override
    public synchronized void audioConfig(AudioCodec codec, byte[] setup) {
        sound.config(codec, setup);
    }

    @Override
    public synchronized void audioPacket(long timeUs, byte[] data) {
        sound.packet(timeUs, data);
    }

    @Override
    public synchronized void deviceMessage(byte[] message) {
        if (control != null) control.send(new ScrcpyDevice(message));
    }

    @Override
    public void ended(String why) {
        synchronized (this) {
            if (state == State.ENDED) return;
            Trace.log("A session lost its display: " + why);
            if (state == State.STARTING) {
                if (control != null) control.fail(ErrorCode.DISPLAY_FAILED, why);
            } else if (control != null) {
                control.send(new SessionEnded(request.id, EndReason.DISPLAY_LOST));
            }
            release();
        }
        onEnded.accept(this);
    }

    /** A video queue dropped frames and needs a key frame. */
    private synchronized void refreshVideo() {
        if (state != State.ENDED) video.requestKeyFrame();
    }

    private void openIfReady() {
        if (state != State.STARTING || displayId < 0 || !video.hasSize()) return;
        state = State.OPEN;
        startLimit.cancel();
        if (control != null) {
            sendOpened();
            video.reportTo(control);
        }
        sound.open(child);
        share.displayOpened(displayId);
        screen.open(displayId);
        apps.open(displayId);
        status.open();
        keyboard.open(displayId, message -> answer(List.of(message)));
        home.open(displayId);
        keys.open(child);
    }

    private void sendOpened() {
        control.send(new SessionOpened(request.id, resumed, displayId, video.width(), video.height()));
    }

    /** Starts the count of silence again. */
    private void hear() {
        lastHeardMs = timers.nowMs();
        if (silence != null) silence.cancel();
        silence = timers.after(SILENT_MS, this::checkSilence);
    }

    private void checkSilence() {
        synchronized (this) {
            if (state == State.ENDED) return;
            long quietMs = timers.nowMs() - lastHeardMs;
            if (quietMs < HOLD_MS) {
                if (quietMs >= SILENT_MS) {
                    closeConnections();
                    screen.back.cancel();
                    video.unheard();
                    sound.unheard();
                }
                long next = quietMs < SILENT_MS ? SILENT_MS : HOLD_MS;
                silence = timers.after(next - quietMs, this::checkSilence);
                return;
            }
        }
        end(EndReason.MAC_SILENT);
    }

    /** Without beats the child ends itself, for the case that this process is killed. */
    private synchronized void beat() {
        if (state == State.ENDED) return;
        child.send(ControlMessages.heartbeat());
        beat = timers.after(BEAT_MS, this::beat);
    }

    private void closeConnections() {
        if (control != null) control.close();
        control = null;
        video.closeConnections();
        sound.close();
    }

    private void release() {
        state = State.ENDED;
        silence.cancel();
        startLimit.cancel();
        if (beat != null) beat.cancel();
        // The control connection stays: the Mac may open another session on it.
        control = null;
        closeConnections();
        screen.end();
        apps.end();
        sound.end();
        status.end();
        controls.end();
        keyboard.end(displayId);
        if (displayId >= 0) share.displayEnded(displayId);
        keys.end();
        tasks.end(child::stop);
    }
}
