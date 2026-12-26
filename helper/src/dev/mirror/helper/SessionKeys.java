package dev.mirror.helper;

import dev.mirror.link.LinkMessage;
import dev.mirror.link.LinkMessages.HardKeyboard;
import dev.mirror.link.LinkMessages.HardKeys;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import java.util.function.Consumer;

/**
 * A keyboard that Android takes for a real one, on the session's display only (UHID). It is there from the start
 * of the session: Android restarts many apps when a keyboard comes, and a game would lose its state.
 *
 * Android repeats a held key by itself. So all keys go up when the Mac is silent or its connection changes.
 * If the Mac still holds one, it says so again with the key's next repeat.
 *
 * Everything runs under the session's lock. press() and the timer take it, and the other calls come with it.
 *
 * Each report has 8 bytes, as in the HID boot protocol:
 *
 * <pre>
 * 0       modifiers, one bit each: Control 0x01, Shift 0x02, Alt 0x04
 * 1       0
 * 2 to 7  the keys that are down, as usages of HID page 7. 0 fills the rest.
 * </pre>
 */
final class SessionKeys {
    /** The Mac pings every 500 ms. */
    static final long SILENT_MS = 1_000;
    static final int MOST_KEYS = 6;
    /** The descriptor allows no higher usage. */
    static final int LARGEST_KEY = 0x65;
    private static final byte CAPS_LOCK = 0x39;
    private static final short ID = 1;
    private static final byte[] NONE = {};
    private static final byte[] NAME = "Mirror".getBytes(StandardCharsets.US_ASCII);
    /** The keyboard of the HID specification, appendix B.1, with keys up to LARGEST_KEY. */
    private static final byte[] DESCRIPTOR = {
        0x05, 0x01, 0x09, 0x06, (byte) 0xa1, 0x01, // A keyboard
        0x05, 0x07, 0x19, (byte) 0xe0, 0x29, (byte) 0xe7, 0x15, 0x00, 0x25, 0x01, 0x75, 0x01, (byte) 0x95, 0x08, (byte) 0x81, 0x02, // 8 modifiers
        (byte) 0x95, 0x01, 0x75, 0x08, (byte) 0x81, 0x01, // 1 byte that is not used
        (byte) 0x95, 0x05, 0x75, 0x01, 0x05, 0x08, 0x19, 0x01, 0x29, 0x05, (byte) 0x91, 0x02, // 5 lamps, from Android
        (byte) 0x95, 0x01, 0x75, 0x03, (byte) 0x91, 0x01, // 3 bits that are not used
        (byte) 0x95, 0x06, 0x75, 0x08, 0x15, 0x00, 0x25, LARGEST_KEY, 0x05, 0x07, 0x19, 0x00, 0x29, LARGEST_KEY, (byte) 0x81, 0x00, // 6 keys
        (byte) 0xc0,
    };

    private final Object lock;
    private final boolean allowed;
    private final Timers timers;
    private final Consumer<LinkMessage> news;
    /** Null before the display opens and after the session. */
    private Child child;
    private int modifiers;
    private byte[] keys = NONE;
    private boolean capsLock;
    private long heardMs;
    private Timers.Timer silence;

    /** news gets HardKeyboard, for the Mac. */
    SessionKeys(Object lock, boolean allowed, Timers timers, Consumer<LinkMessage> news) {
        this.lock = lock;
        this.allowed = allowed;
        this.timers = timers;
        this.news = news;
    }

    /** Null when the message may pass, otherwise what is wrong with it. */
    static String problem(HardKeys message) {
        if (message.keys.length > MOST_KEYS) {
            return "HardKeys has " + message.keys.length + " keys. Expected at most " + MOST_KEYS + ".";
        }
        for (byte key : message.keys) {
            // 1 to 3 are error codes.
            if (key < 4 || key > LARGEST_KEY) return "HardKeys has key " + (key & 0xff) + ". Expected 4 to " + LARGEST_KEY + ".";
        }
        return null;
    }

    void open(Child display) {
        if (!allowed) return;
        child = display;
        child.send(create());
        tell();
    }

    /** Another connection drives the session, and its Mac knows nothing yet. */
    void resume() {
        release();
        if (child != null) tell();
    }

    void end() {
        stopWaiting();
        child = null;
    }

    /** Any message proves that the Mac is there. */
    void heard() {
        heardMs = timers.nowMs();
    }

    /** The keys that are down now, for a message that problem() lets pass. */
    void press(HardKeys message) {
        synchronized (lock) {
            if (child == null) return;
            if (message.capsLock != capsLock && message.keys.length > 0) {
                byte[] held = Arrays.copyOf(keys, Math.min(keys.length, MOST_KEYS - 1) + 1);
                held[held.length - 1] = CAPS_LOCK;
                child.send(report(modifiers, held));
                child.send(report(modifiers, keys));
                capsLock = message.capsLock;
            }
            modifiers = message.modifiers;
            keys = message.keys;
            child.send(report(modifiers, keys));
            stopWaiting();
            heard();
            if (isHeld()) silence = timers.after(SILENT_MS, this::checkSilence);
        }
    }

    void release() {
        stopWaiting();
        if (child == null || !isHeld()) return;
        modifiers = 0;
        keys = NONE;
        child.send(report(0, NONE));
    }

    private void checkSilence() {
        synchronized (lock) {
            if (child == null || !isHeld()) return;
            long quietMs = timers.nowMs() - heardMs;
            if (quietMs >= SILENT_MS) release();
            else silence = timers.after(SILENT_MS - quietMs, this::checkSilence);
        }
    }

    private boolean isHeld() {
        return modifiers != 0 || keys.length > 0;
    }

    private void stopWaiting() {
        if (silence != null) silence.cancel();
        silence = null;
    }

    private void tell() {
        news.accept(new HardKeyboard(true));
    }

    /** scrcpy control message 12: u16 id, u16 vendor, u16 product, u8 and the name, u16 and the descriptor. */
    private static byte[] create() {
        return ByteBuffer.allocate(10 + NAME.length + DESCRIPTOR.length).put((byte) 12).putShort(ID).putShort((short) 0).putShort((short) 0)
            .put((byte) NAME.length).put(NAME).putShort((short) DESCRIPTOR.length).put(DESCRIPTOR).array();
    }

    /** scrcpy control message 13: u16 id, u16 and the report. */
    static byte[] report(int modifiers, byte... keys) {
        byte[] report = Arrays.copyOf(new byte[] {(byte) modifiers}, 2 + MOST_KEYS);
        System.arraycopy(keys, 0, report, 2, keys.length);
        return ByteBuffer.allocate(5 + report.length).put((byte) 13).putShort(ID).putShort((short) report.length).put(report).array();
    }
}
