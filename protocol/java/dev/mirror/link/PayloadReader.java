package dev.mirror.link;

import java.nio.ByteBuffer;
import java.nio.charset.CharacterCodingException;
import java.nio.charset.StandardCharsets;
import java.util.UUID;

/**
 * Reads the fields of one payload in order. Numbers are big-endian and there is no padding.
 *
 * <pre>
 * Field   Bytes
 * u8      0: value
 * u16     0 to 1: value
 * u32     0 to 3: value
 * u64     0 to 7: value
 * bool    0: 0 or 1
 * enum    0: a listed value
 * id      0 to 15: a UUID
 * string  0 to 1: length n as u16, 2 to n + 1: UTF-8
 * bytes   0 to 3: length n as u32, 4 to n + 3: content
 * </pre>
 *
 * Bytes left after the last known field come from a newer minor version. Nothing reads them.
 */
public final class PayloadReader {
    // A ByteBuffer is big-endian unless told otherwise.
    private final ByteBuffer rest;
    private final LinkMessages.Type type;

    PayloadReader(byte[] payload, LinkMessages.Type type) {
        rest = ByteBuffer.wrap(payload);
        this.type = type;
    }

    int u8(String field) throws LinkException {
        need(1, field);
        return rest.get() & 0xff;
    }

    int u16(String field) throws LinkException {
        need(2, field);
        return rest.getShort() & 0xffff;
    }

    long u32(String field) throws LinkException {
        need(4, field);
        return rest.getInt() & 0xffffffffL;
    }

    /** All 64 bits. A value of 2^63 or more reads as negative. */
    long u64(String field) throws LinkException {
        need(8, field);
        return rest.getLong();
    }

    boolean bool(String field) throws LinkException {
        int value = u8(field);
        if (value > 1) {
            throw new LinkException(LinkException.Kind.BAD_BOOL,
                name(type) + " has " + value + " in field " + field + ". Expected 0 or 1.");
        }
        return value == 1;
    }

    UUID id(String field) throws LinkException {
        need(16, field);
        long high = rest.getLong();
        return new UUID(high, rest.getLong());
    }

    String string(String field) throws LinkException {
        ByteBuffer bytes = ByteBuffer.wrap(take(u16(field), field));
        try {
            // Unlike new String(...), a new decoder reports bad bytes instead of replacing them.
            return StandardCharsets.UTF_8.newDecoder().decode(bytes).toString();
        } catch (CharacterCodingException e) {
            throw new LinkException(LinkException.Kind.INVALID_UTF8,
                name(type) + " has bytes in field " + field + " that are not UTF-8.");
        }
    }

    byte[] bytes(String field) throws LinkException {
        return take(u32(field), field);
    }

    LinkException unknownValue(String enumeration, String field, int value) {
        return new LinkException(LinkException.Kind.UNKNOWN_VALUE,
            name(type) + " has " + value + " in field " + field + ". Expected a known " + enumeration + ".");
    }

    static String name(LinkMessages.Type type) {
        return type + " (type " + type.value + ")";
    }

    private byte[] take(long count, String field) throws LinkException {
        // The check comes first, so a false length reserves no memory.
        need(count, field);
        byte[] bytes = new byte[(int) count];
        rest.get(bytes);
        return bytes;
    }

    private void need(long count, String field) throws LinkException {
        if (rest.remaining() < count) {
            throw new LinkException(LinkException.Kind.PAYLOAD_TOO_SHORT,
                name(type) + " is too short: field " + field + " needs " + count + " bytes and "
                    + rest.remaining() + " are left.");
        }
    }
}
