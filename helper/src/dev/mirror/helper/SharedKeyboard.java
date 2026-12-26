package dev.mirror.helper;

import dev.mirror.link.LinkMessage;
import dev.mirror.link.LinkMessages.TextField;
import dev.mirror.link.LinkMessages.TextKind;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.Executor;
import java.util.function.Consumer;

/**
 * Selects Mirror Keyboard while somebody works on the Mac, and the user's own keyboard at all other times.
 *
 * Android has one keyboard for all displays, and Mirror's shows nothing on the screen. So the user's own one
 * comes back when a finger touches the phone, when a text field opens on a display that is not a session's,
 * and when the last session ends. If this process dies, Mirror Keyboard sees it and leaves by itself.
 *
 * Calls return at once. The fields without volatile are used on the worker only.
 */
final class SharedKeyboard {
    /** After a failure, for example on a phone whose Mirror app is too old. */
    static final long RETRY_MS = 10_000;
    private static final TextField NO_FIELD = new TextField(0, TextKind.NONE, 0, "", 0, 0, false);

    /** One display that a session shows. */
    private static final class Place {
        final Consumer<LinkMessage> send;
        volatile LinkMessage field;
        volatile LinkMessage caret;

        Place(Consumer<LinkMessage> send) {
            this.send = send;
        }
    }

    private final PhoneKeyboard phone;
    private final Executor worker;
    private final Timers timers;
    private final Map<Integer, Place> places = new ConcurrentHashMap<>();
    /** The Mac is in use, as far as the last call says. */
    private volatile boolean wanted;
    /** Null while Mirror Keyboard is not selected. */
    private volatile PhoneKeyboard.Line line;
    /** The last try that failed. */
    private volatile long triedMs = -RETRY_MS;
    /** The user's own keyboard. "" when it is not known. */
    private String own = "";

    SharedKeyboard(PhoneKeyboard phone, Executor worker, Timers timers) {
        this.phone = phone;
        this.worker = worker;
        this.timers = timers;
    }

    /** For a phone without Mirror Keyboard. */
    static SharedKeyboard none() {
        return new SharedKeyboard(null, Runnable::run, null);
    }

    /** send gets the news about text fields on this display, on any thread. */
    void open(int displayId, Consumer<LinkMessage> send) {
        places.put(displayId, new Place(send));
        macUsed();
    }

    /** Another connection drives the session, and its Mac knows nothing yet. */
    void repeat(int displayId) {
        Place place = places.get(displayId);
        if (place == null) return;
        LinkMessage field = place.field;
        LinkMessage caret = place.caret;
        if (field != null) place.send.accept(field);
        if (field != null && caret != null) place.send.accept(caret);
    }

    void end(int displayId) {
        if (places.remove(displayId) != null && places.isEmpty()) giveBack();
    }

    /** Somebody works in a window on the Mac. */
    void macUsed() {
        if (phone == null || wanted && line != null || places.isEmpty() || timers.nowMs() - triedMs < RETRY_MS) return;
        wanted = true;
        worker.execute(() -> SessionScreen.guarded("No Mirror Keyboard", this::take));
    }

    /** A finger is on the phone's own screen, locked or not. */
    void phoneTouched() {
        giveBack();
    }

    /** EditText or PressKey, in the order of the calls. Without Mirror Keyboard it is dropped. */
    void send(LinkMessage message) {
        PhoneKeyboard.Line open = line;
        if (open != null) open.send(message);
    }

    private void giveBack() {
        if (!wanted) return;
        wanted = false;
        worker.execute(() -> SessionScreen.guarded("Mirror Keyboard stays selected", this::leave));
    }

    private void take() {
        if (line != null || !wanted) return;
        triedMs = timers.nowMs();
        String now = phone.selected();
        if (!now.equals(PhoneKeyboard.MIRROR)) own = now;
        // First the line: a keyboard that nobody holds leaves at once.
        Link events = new Link();
        PhoneKeyboard.Line open = phone.connect(events);
        events.line = open;
        line = open;
        try {
            phone.enable();
            phone.select(PhoneKeyboard.MIRROR);
        } catch (RuntimeException e) {
            line = null;
            open.close();
            // The first problem is the one to tell.
            SessionScreen.guarded("Mirror Keyboard stays enabled", phone::disable);
            throw e;
        }
        triedMs = -RETRY_MS;
    }

    private void leave() {
        PhoneKeyboard.Line open = line;
        if (open == null || wanted) return;
        line = null;
        forget();
        try {
            // The user may have chosen another one meanwhile.
            if (phone.selected().equals(PhoneKeyboard.MIRROR)) {
                if (own.isEmpty()) open.leave();
                else phone.select(own);
            }
        } finally {
            open.close();
        }
        // Otherwise the user's own keyboard offers a way to a keyboard that shows nothing.
        if (!own.isEmpty()) phone.disable();
    }

    /** The windows have no text field any more. */
    private void forget() {
        for (Place place : places.values()) {
            boolean had = place.field != null;
            place.field = null;
            place.caret = null;
            if (had) place.send.accept(NO_FIELD);
        }
    }

    /** What one line tells. News of an old line does not count. */
    private final class Link implements PhoneKeyboard.Events {
        volatile PhoneKeyboard.Line line;

        @Override
        public void message(int displayId, LinkMessage message) {
            if (line != null && line != SharedKeyboard.this.line) return;
            Place place = places.get(displayId);
            boolean isField = message instanceof TextField;
            if (place == null) {
                if (isField && ((TextField) message).kind != TextKind.NONE) giveBack();
                return;
            }
            if (isField) {
                place.caret = null;
                place.field = message;
            } else {
                place.caret = message;
            }
            place.send.accept(message);
        }

        @Override
        public void left() {
            gone(true);
        }

        @Override
        public void died() {
            gone(false);
        }

        private void gone(boolean disables) {
            worker.execute(() -> SessionScreen.guarded("Mirror Keyboard is gone", () -> {
                if (line == null || line != SharedKeyboard.this.line) return;
                SharedKeyboard.this.line = null;
                wanted = false;
                line.close();
                forget();
                if (disables) phone.disable();
            }));
        }
    }
}
