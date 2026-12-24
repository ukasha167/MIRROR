package dev.mirror.helper;

import java.io.DataInputStream;
import java.io.EOFException;
import java.io.IOException;
import java.io.InputStream;
import java.nio.ByteBuffer;

/**
 * Cuts what scrcpy-server writes to its control socket into single messages.
 *
 * <pre>
 * Big-endian. Byte 0 is the type:
 *
 * 0  clipboard        1 to 4: length n as u32, 5 to n + 4: UTF-8 text
 * 1  clipboard set    1 to 8: sequence number as u64
 * 2  UHID output      1 to 2: device id as u16, 3 to 4: length n as u16, 5 to n + 4: data
 * </pre>
 */
final class ScrcpyDeviceReader {
    /** scrcpy cuts a clipboard text so that the message fits 256 KiB. */
    private static final int LARGEST = 1 << 18;

    private ScrcpyDeviceReader() {}

    /** Reads until the stream ends. */
    static void read(InputStream stream, ChildListener listener) throws IOException {
        DataInputStream in = new DataInputStream(stream);
        while (true) {
            int type = in.read();
            if (type < 0) return;
            try {
                listener.deviceMessage(readRest(in, type));
            } catch (EOFException e) {
                return;
            }
        }
    }

    private static byte[] readRest(DataInputStream in, int type) throws IOException {
        switch (type) {
            case 0: {
                int length = in.readInt();
                if (length < 0 || length > LARGEST) {
                    throw new IOException("scrcpy-server sends a clipboard of " + (length & 0xffffffffL)
                        + " bytes. Expected at most " + LARGEST + ".");
                }
                ByteBuffer message = ByteBuffer.allocate(5 + length).put((byte) type).putInt(length);
                in.readFully(message.array(), 5, length);
                return message.array();
            }
            case 1:
                return ByteBuffer.allocate(9).put((byte) type).putLong(in.readLong()).array();
            case 2: {
                int id = in.readUnsignedShort();
                int length = in.readUnsignedShort();
                ByteBuffer message = ByteBuffer.allocate(5 + length).put((byte) type)
                    .putShort((short) id).putShort((short) length);
                in.readFully(message.array(), 5, length);
                return message.array();
            }
            default:
                throw new IOException("scrcpy-server sends device message type " + type + ". Expected 0, 1 or 2.");
        }
    }
}
