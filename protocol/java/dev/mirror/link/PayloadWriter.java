package dev.mirror.link;

import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import java.util.UUID;

/**
 * Writes one frame: the header, then the fields in order. {@link PayloadReader} shows the layout
 * of each field and {@link FrameReader} the layout of the header.
 */
public final class PayloadWriter {
    private final LinkMessages.Type type;
    private final int limit;
    private ByteBuffer frame = ByteBuffer.allocate(64);

    PayloadWriter(LinkMessages.Type type) {
        this.type = type;
        // Hello, Welcome and Failure have to fit the limit that applies before Welcome.
        limit = type.channel == null ? LinkMessages.LIMIT_BEFORE_WELCOME : type.channel.limit;
        frame.putShort((short) type.value);
        frame.putShort((short) (type.since > 0 ? FrameReader.OPTIONAL_FLAG : 0));
        frame.putInt(0); // length, set by finish()
    }

    void u8(int value, String field) throws LinkException {
        check(value, 0xff, field);
        reserve(1);
        frame.put((byte) value);
    }

    void u16(int value, String field) throws LinkException {
        check(value, 0xffff, field);
        reserve(2);
        frame.putShort((short) value);
    }

    void u32(long value, String field) throws LinkException {
        check(value, 0xffffffffL, field);
        reserve(4);
        frame.putInt((int) value);
    }

    void u64(long value, String field) throws LinkException {
        reserve(8);
        frame.putLong(value);
    }

    void bool(boolean value, String field) throws LinkException {
        u8(value ? 1 : 0, field);
    }

    void id(UUID value, String field) throws LinkException {
        reserve(16);
        frame.putLong(value.getMostSignificantBits());
        frame.putLong(value.getLeastSignificantBits());
    }

    /** Half of a surrogate pair has no UTF-8 form. Java writes "?" in its place. */
    void string(String value, String field) throws LinkException {
        byte[] utf8 = value.getBytes(StandardCharsets.UTF_8);
        u16(utf8.length, field);
        reserve(utf8.length);
        frame.put(utf8);
    }

    void bytes(byte[] value, String field) throws LinkException {
        reserve(4L + value.length);
        frame.putInt(value.length);
        frame.put(value);
    }

    /** The finished frame. */
    byte[] finish() {
        frame.putInt(4, frame.position() - FrameReader.HEADER_SIZE);
        byte[] bytes = frame.array();
        return bytes.length == frame.position() ? bytes : Arrays.copyOf(bytes, frame.position());
    }

    private void check(long value, long largest, String field) throws LinkException {
        if (value < 0 || value > largest) {
            throw new LinkException(LinkException.Kind.OUT_OF_RANGE,
                PayloadReader.name(type) + " cannot hold " + value + " in field " + field
                    + ". Expected 0 to " + largest + ".");
        }
    }

    /** Checks the limit before the frame grows. */
    private void reserve(long count) throws LinkException {
        long length = frame.position() - FrameReader.HEADER_SIZE + count;
        if (length > limit) {
            throw FrameReader.tooLarge(type.value, length, limit);
        }
        if (frame.remaining() < count) {
            // A large field, such as a video frame, gets the exact size. Small ones double it.
            int size = Math.max(frame.position() + (int) count, Math.min(frame.capacity() * 2, 4096));
            byte[] grown = Arrays.copyOf(frame.array(), size);
            int position = frame.position();
            frame = ByteBuffer.wrap(grown);
            frame.position(position);
        }
    }
}
