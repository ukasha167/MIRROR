package dev.mirror.link;

import java.io.IOException;
import java.io.InputStream;
import java.nio.ByteBuffer;

/**
 * Reads messages from the stream of one connection.
 *
 * <pre>
 * Frame layout, big-endian:
 *
 * Bytes   Field    Size  Meaning
 * 0 to 1  type     u16   LinkMessages.Type
 * 2 to 3  flags    u16   Bit 0: skip this message when its type is unknown
 * 4 to 7  length   u32   Bytes of payload that follow
 * 8 on    payload        PayloadReader shows the fields
 * </pre>
 *
 * The header is checked in this order before any memory is reserved for the payload: length,
 * type, side, channel. After a LinkException the position in the stream is lost: close the
 * connection.
 */
public final class FrameReader {
    static final int HEADER_SIZE = 8;
    private static final int OPTIONAL_FLAG = 1;

    private final InputStream in;
    private final LinkMessages.Side sender;
    /** Null until open(). */
    private LinkMessages.Channel channel;

    /** sender is the other side, whose messages arrive here. */
    public FrameReader(InputStream in, LinkMessages.Side sender) {
        this.in = in;
        this.sender = sender;
    }

    /**
     * Call this when Welcome was received or sent. Until then only Hello, Welcome and Failure are
     * accepted, with the small limit.
     */
    public void open(LinkMessages.Channel channel) {
        this.channel = channel;
    }

    /** Waits for the next message. Null when the connection closed between two frames. */
    public LinkMessage next() throws IOException {
        while (true) {
            byte[] header = new byte[HEADER_SIZE];
            int count = fill(header, HEADER_SIZE);
            if (count == 0) return null;
            if (count < HEADER_SIZE) throw closed(HEADER_SIZE, count);

            ByteBuffer fields = ByteBuffer.wrap(header);
            int number = fields.getShort() & 0xffff;
            int flags = fields.getShort() & 0xffff;
            long length = fields.getInt() & 0xffffffffL;

            int limit = channel == null ? LinkMessages.LIMIT_BEFORE_WELCOME : channel.limit;
            if (length > limit) throw tooLarge(number, length, limit);

            LinkMessages.Type type = LinkMessages.Type.of(number);
            if (type == null) {
                if ((flags & OPTIONAL_FLAG) == 0) {
                    throw new LinkException(LinkException.Kind.UNKNOWN_TYPE,
                        "Unknown message type " + number + " without the optional flag. Expected a type from"
                            + " protocol version " + LinkMessages.MAJOR + "." + LinkMessages.MINOR + ".");
                }
                skip((int) length);
                continue;
            }
            check(type);

            byte[] payload = new byte[(int) length];
            count = fill(payload, payload.length);
            if (count < payload.length) throw closed(payload.length, count);
            return LinkMessages.read(type, new PayloadReader(payload, type));
        }
    }

    static LinkException tooLarge(int type, long length, int limit) {
        return new LinkException(LinkException.Kind.PAYLOAD_TOO_LARGE,
            "Message type " + type + " has a payload of " + length + " bytes. Expected at most " + limit + ".");
    }

    private void check(LinkMessages.Type type) throws LinkException {
        if (type.sender != sender) {
            throw new LinkException(LinkException.Kind.WRONG_SIDE,
                PayloadReader.name(type) + " arrived from the wrong side. Only " + type.sender
                    + " sends it, and this reader expects messages from " + sender + ".");
        }
        if (type.channel != null && type.channel != channel) {
            throw new LinkException(LinkException.Kind.WRONG_CHANNEL, channel == null
                ? PayloadReader.name(type) + " arrived before Welcome. Expected Hello, Welcome or Failure."
                : PayloadReader.name(type) + " arrived on the " + channel + " channel. Expected it on "
                    + type.channel + ".");
        }
    }

    /** Reads until the buffer holds size bytes or the stream ends. Returns the number of bytes read. */
    private int fill(byte[] buffer, int size) throws IOException {
        int count = 0;
        while (count < size) {
            int read = in.read(buffer, count, size - count);
            if (read < 0) break;
            count += read;
        }
        return count;
    }

    private void skip(int length) throws IOException {
        byte[] scratch = new byte[Math.min(length, 8192)];
        int left = length;
        while (left > 0) {
            int size = Math.min(left, scratch.length);
            int count = fill(scratch, size);
            if (count < size) throw closed(length, length - left + count);
            left -= count;
        }
    }

    private static LinkException closed(int expected, int actual) {
        return new LinkException(LinkException.Kind.CLOSED_INSIDE_FRAME,
            "The connection closed inside a frame, after " + actual + " of " + expected + " bytes.");
    }
}
