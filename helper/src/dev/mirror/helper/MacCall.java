package dev.mirror.helper;

import dev.mirror.link.LinkMessages.CallPhase;
import dev.mirror.link.LinkMessages.CallState;
import dev.mirror.link.LinkMessages.CallerVoice;
import java.util.concurrent.Executor;

/**
 * One call that the user takes on the Mac. Everything but say() runs on the worker.
 *
 * Android tells the shell user nothing when a call begins or ends, so this looks twice a second, and only while the
 * Mac has a call.
 */
final class MacCall {
    static final int MAX_VOICE_BYTES = 4_096;
    static final long LOOK_MS = 500;
    /** Then the app did not press Answer, or its call is one that Telecom has to answer. */
    static final long ASK_TELECOM_MS = 2_000;
    static final long GIVE_UP_MS = 15_000;
    /** Time for the link to come back before the phone takes the sound again. */
    static final long LOST_MS = 5_000;

    private final ContinuityPhone app;
    private final CallSound sound;
    private final Executor worker;
    private final Timers timers;

    private String key;
    private long since;
    private boolean askedTelecom;
    /** Counts the calls, so that a look for an old one does nothing. */
    private int number;
    private volatile ControlLink mac;
    private volatile CallSound.Voices voices;

    MacCall(ContinuityPhone app, CallSound sound, Executor worker, Timers timers) {
        this.app = app;
        this.sound = sound;
        this.worker = worker;
        this.timers = timers;
    }

    void silence() {
        sound.silence();
    }

    void answer(ControlLink link, String wanted) {
        // The last call ended a moment ago, and this did not look since.
        if (voices != null && (!wanted.equals(key) || sound.state() != CallSound.State.TALKING)) end(null);
        mac = link;
        if (key != null) {
            // The same call over a new connection.
            tell(voices != null ? CallPhase.TALKING : CallPhase.CONNECTING);
            return;
        }
        key = wanted;
        since = timers.nowMs();
        askedTelecom = false;
        number++;
        tell(CallPhase.CONNECTING);
        if (sound.state() != CallSound.State.TALKING) SessionScreen.guarded("The app does not answer", () -> app.answerCall(wanted));
        look();
    }

    void hangUp(String wanted) {
        SessionScreen.guarded("The app does not hang up", () -> app.hangUp(wanted));
        timers.after(ASK_TELECOM_MS, () -> worker.execute(() -> {
            if (key != null && sound.state() != CallSound.State.NONE) SessionScreen.guarded("Telecom does not hang up", sound::endCall);
        }));
    }

    void say(ControlLink link, byte[] pcm) {
        CallSound.Voices open = voices;
        if (open != null && link == mac) open.say(pcm);
    }

    void lost(ControlLink link) {
        if (key == null || link != mac) return;
        mac = null;
        int call = number;
        timers.after(LOST_MS, () -> worker.execute(() -> {
            if (call == number && mac == null) end(null);
        }));
    }

    private void look() {
        if (key == null) return;
        long waited = timers.nowMs() - since;
        CallSound.State now = sound.state();
        if (voices != null) {
            if (now != CallSound.State.TALKING) {
                end(CallPhase.ENDED);
                return;
            }
        } else if (now == CallSound.State.TALKING) {
            if (!open()) return;
        } else if (waited >= GIVE_UP_MS) {
            end(CallPhase.FAILED);
            return;
        } else if (waited >= ASK_TELECOM_MS && now == CallSound.State.NONE) {
            // The caller gave up.
            end(CallPhase.ENDED);
            return;
        } else if (waited >= ASK_TELECOM_MS && !askedTelecom) {
            askedTelecom = true;
            SessionScreen.guarded("Telecom does not answer", sound::acceptRinging);
        }
        int call = number;
        timers.after(LOOK_MS, () -> worker.execute(() -> {
            if (call == number) look();
        }));
    }

    private boolean open() {
        try {
            voices = sound.open(this::heard);
            tell(CallPhase.TALKING);
            return true;
        } catch (RuntimeException e) {
            Trace.log("No sound of the call for the Mac", e);
            end(CallPhase.FAILED);
            return false;
        }
    }

    private void heard(byte[] pcm) {
        ControlLink link = mac;
        if (link == null) return;
        synchronized (link) {
            link.send(new CallerVoice(pcm));
        }
    }

    private void end(CallPhase phase) {
        CallSound.Voices open = voices;
        voices = null;
        key = null;
        number++;
        // Closing takes up to a second, and the Mac shows the call until it hears of the end.
        if (phase != null) tell(phase);
        if (open != null) open.close();
        mac = null;
    }

    private void tell(CallPhase phase) {
        ControlLink link = mac;
        if (link == null) return;
        synchronized (link) {
            link.send(new CallState(phase));
        }
    }
}
