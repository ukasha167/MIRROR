package dev.mirror.helper;

import dev.mirror.link.LinkMessages.TouchPair;
import dev.mirror.link.LinkMessages.TouchpadScroll;

import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;

/**
 * Checks scrcpy control messages from the Mac, and makes those the helper sends itself.
 *
 * scrcpy-server reads its control socket as one stream and trusts every length in it. A message
 * with a wrong length would shift all later ones, so only a message whose size is exactly right
 * may pass.
 *
 * <pre>
 * Big-endian. Byte 0 is the type. Sizes include it.
 *
 * Type                               Size
 * 0  key                             14
 * 1  text                            5 + n    n: u32 at 1
 * 2  touch                           32
 * 3  scroll                          21
 * 4  Back or screen on               2
 * 5, 6, 7, 11, 15, 17, 19, 20, 127   1
 * 8  get clipboard                   2
 * 9  set clipboard                   14 + n   n: u32 at 10
 * 10 display power, 18 torch         2
 * 12 UHID create                     8 + n + 2 + m   n: u8 at 7, m: u16 after the name
 * 13 UHID input                      5 + n    n: u16 at 3
 * 14 UHID destroy                    3
 * 16 start app                       2 + n    n: u8 at 1
 * 21 resize display                  5
 * 22 scan file                       5 + n    n: u32 at 1
 * </pre>
 */
final class ControlMessages {
    private static final int LARGEST = 1 << 18;
    private static final int START_APP = 16;
    /** 120 to 127 exist only in our fork. The helper alone sends 120 to 126, so the Mac may not. */
    private static final byte TOUCH_PAIR = 120;
    private static final byte TOUCHPAD_SCROLL = 121;
    private static final byte SOUND_ON_PHONE = 122;
    private static final byte RESIZE_DISPLAY = 123;
    private static final byte SET_VIDEO_BIT_RATE = 124;
    private static final byte REQUEST_KEY_FRAME = 125;
    private static final byte SET_CAPTURE_PAUSED = 126;
    private static final byte HEARTBEAT = 127;

    private ControlMessages() {}

    /** Tells the server that its client is still there. */
    static byte[] heartbeat() {
        return new byte[] {HEARTBEAT};
    }

    /** The encoder goes on, unless the picture is still: then the server starts it again. */
    static byte[] requestKeyFrame() {
        return new byte[] {REQUEST_KEY_FRAME};
    }

    /** Unlike message 21, it sets the density too. */
    static byte[] resizeDisplay(int width, int height, int dpi) {
        return ByteBuffer.allocate(7).put(RESIZE_DISPLAY).putShort((short) width).putShort((short) height)
            .putShort((short) dpi).array();
    }

    /**
     * One step of a scroll with two fingers. Byte 1 is the action, then i32 x, i32 y, u16 width, u16 height, f32 dx, f32 dy, u64 time
     * in ms: 30 bytes.
     */
    static byte[] touchpadScroll(TouchpadScroll step) {
        return ByteBuffer.allocate(30).put(TOUCHPAD_SCROLL).put((byte) step.action.value).putInt(step.x).putInt(step.y)
            .putShort((short) step.width).putShort((short) step.height)
            .putFloat(pixels(step.dx)).putFloat(pixels(step.dy)).putLong(step.timeMs).array();
    }

    /** Two fingers. Byte 1 is the action, then i32 x and y of each finger, u16 width, u16 height, u64 time in ms: 30 bytes. */
    static byte[] touchPair(TouchPair step) {
        return ByteBuffer.allocate(30).put(TOUCH_PAIR).put((byte) step.action.value).putInt(step.x0).putInt(step.y0)
            .putInt(step.x1).putInt(step.y1).putShort((short) step.width).putShort((short) step.height).putLong(step.timeMs).array();
    }

    /** From 1/256 of a pixel, signed, in a u32. */
    private static float pixels(long value) {
        return (int) value / 256f;
    }

    static byte[] setVideoBitRate(int bitsPerSecond) {
        return ByteBuffer.allocate(5).put(SET_VIDEO_BIT_RATE).putInt(bitsPerSecond).array();
    }

    /**
     * Stops the encoder, the sound, both or neither. Byte 1 is the sum of 1 (picture) and 2 (sound).
     * When the picture starts again, parameter sets and a key frame come first.
     */
    static byte[] setCapturePaused(boolean picture, boolean sound) {
        return new byte[] {SET_CAPTURE_PAUSED, (byte) ((picture ? 1 : 0) + (sound ? 2 : 0))};
    }

    /** The phone plays the sound itself, except that of these apps. Or the Mac plays it. Byte 1 is 1 or 0, then a u16 count and u32 uids. */
    static byte[] setSoundOnPhone(boolean on, int... silentUids) {
        ByteBuffer message = ByteBuffer.allocate(4 + 4 * silentUids.length).put(SOUND_ON_PHONE).put((byte) (on ? 1 : 0))
            .putShort((short) silentUids.length);
        for (int uid : silentUids) message.putInt(uid);
        return message.array();
    }

    /**
     * True when somebody clicked, scrolled or typed. A pointer that only moves over the window does not
     * count. For a message that problem() lets pass.
     */
    static boolean showsUse(byte[] message) {
        switch (message[0]) {
            case 0: case 1: case 3: case 4: case START_APP: return true;
            // Byte 1 is the action. 0 is a finger that goes down, or a gesture that begins.
            case 2: case TOUCHPAD_SCROLL: case TOUCH_PAIR: return message[1] == 0;
            default: return false;
        }
    }

    static byte[] startApp(String packageName) {
        if (!PackageName.isValid(packageName)) throw new IllegalArgumentException("not a package name");
        byte[] name = packageName.getBytes(StandardCharsets.US_ASCII);
        return ByteBuffer.allocate(2 + name.length).put((byte) START_APP).put((byte) name.length).put(name).array();
    }

    /** For a message that problem() lets pass. */
    static boolean startsApp(byte[] message) {
        return message[0] == START_APP;
    }

    /** Null when the message may pass, otherwise what is wrong with it. */
    static String problem(byte[] message) {
        if (message.length == 0) return "A scrcpy control message is empty.";
        if (message.length > LARGEST) {
            return "A scrcpy control message has " + message.length + " bytes. Expected at most " + LARGEST + ".";
        }
        int type = message[0] & 0xff;
        long expected = size(type, ByteBuffer.wrap(message));
        if (expected < 0) return "scrcpy control message type " + type + " is unknown.";
        if (expected != message.length) {
            return "scrcpy control message type " + type + " has " + message.length + " bytes. Expected " + expected + ".";
        }
        if (type == START_APP) {
            String name = new String(message, 2, message.length - 2, StandardCharsets.UTF_8);
            // A leading + makes scrcpy stop the app first.
            if (!PackageName.isValid(name.startsWith("+") ? name.substring(1) : name)) {
                return "scrcpy control message type 16 does not hold a package name.";
            }
        }
        return null;
    }

    /** The size the message must have, or -1 for an unknown type. */
    private static long size(int type, ByteBuffer message) {
        switch (type) {
            case 0: return 14;
            case 1: case 22: return 5 + number(message, 1, 4);
            case 2: return 32;
            case 3: return 21;
            case 4: case 8: case 10: case 18: return 2;
            case 5: case 6: case 7: case 11: case 15: case 17: case 19: case 20: case HEARTBEAT: return 1;
            case 9: return 14 + number(message, 10, 4);
            case 12: {
                long name = number(message, 7, 1);
                return 10 + name + number(message, 8 + (int) name, 2);
            }
            case 13: return 5 + number(message, 3, 2);
            case 14: return 3;
            case START_APP: return 2 + number(message, 1, 1);
            case 21: return 5;
            default: return -1;
        }
    }

    /** 0 when the message ends before the number: size() then gives more than the message has. */
    private static long number(ByteBuffer message, int at, int bytes) {
        if (at + bytes > message.capacity()) return 0;
        long value = 0;
        for (int i = 0; i < bytes; i++) value = value << 8 | (message.get(at + i) & 0xff);
        return value;
    }
}
