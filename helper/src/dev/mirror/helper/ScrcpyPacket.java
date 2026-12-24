package dev.mirror.helper;

import java.io.DataInputStream;
import java.io.IOException;

/**
 * The header in front of each packet of scrcpy's video and sound.
 *
 * <pre>
 * 12 bytes, big-endian.
 *
 * Bytes     Field   Meaning
 * 0 to 7    u64     Bit 63: a size packet, see below. Bit 62: codec setup. Bit 61: key frame.
 *                   Bits 0 to 60: time in microseconds, on the phone's monotonic clock.
 * 8 to 11   u32     Bytes of data that follow
 *
 * Size packet, video only. No data follows:
 * 0 to 3    u32     Bit 31 is set. Bit 0: the client asked for this size.
 * 4 to 7    u32     Width
 * 8 to 11   u32     Height
 * </pre>
 */
final class ScrcpyPacket {
    private static final long SIZE = 1L << 63;
    private static final long SETUP = 1L << 62;
    private static final long KEY_FRAME = 1L << 61;

    final boolean isSize;
    final boolean isSetup;
    final boolean isKeyFrame;
    final long timeUs;
    final int width;
    final int height;
    /** Empty for a size packet. */
    final byte[] data;

    private ScrcpyPacket(long first, int second, byte[] data) {
        isSize = (first & SIZE) != 0;
        isSetup = !isSize && (first & SETUP) != 0;
        isKeyFrame = !isSize && (first & KEY_FRAME) != 0;
        timeUs = first & (KEY_FRAME - 1);
        width = isSize ? (int) first : 0;
        height = isSize ? second : 0;
        this.data = data;
    }

    /** Checks the length against the limit before it reserves memory. */
    static ScrcpyPacket read(DataInputStream in, int limit, String stream) throws IOException {
        long first = in.readLong();
        int second = in.readInt();
        if ((first & SIZE) != 0) return new ScrcpyPacket(first, second, new byte[0]);
        if (second < 0 || second > limit) {
            throw new IOException("A " + stream + " packet has " + (second & 0xffffffffL)
                + " bytes. Expected at most " + limit + ".");
        }
        byte[] data = new byte[second];
        in.readFully(data);
        return new ScrcpyPacket(first, second, data);
    }
}
