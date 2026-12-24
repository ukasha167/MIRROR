package dev.mirror.helper;

import dev.mirror.link.LinkMessages.Channel;
import dev.mirror.link.LinkMessages.VideoCodec;
import java.io.DataInputStream;
import java.io.EOFException;
import java.io.IOException;
import java.io.InputStream;

/**
 * Reads the video socket of scrcpy-server.
 *
 * <pre>
 * Bytes      Field   Meaning
 * 0          u8      0, sent at once to prove that the connection works
 * 1 to 64            Device name, UTF-8, filled up with zeros. Not used.
 * 65 to 68   u32     Codec: "h264" or "h265" in ASCII
 * 69 on              Packets, see ScrcpyPacket
 * </pre>
 */
final class ScrcpyVideoReader {
    /** VideoFrame adds 13 bytes to the data. */
    private static final int LIMIT = Channel.VIDEO.limit - 16;
    private static final int LARGEST_SIDE = 0xffff;

    private ScrcpyVideoReader() {}

    static int codecNumber(VideoCodec codec) {
        return codec == VideoCodec.H264 ? 0x68323634 : 0x68323635;
    }

    /** Reads until the stream ends. The caller has read the first byte. */
    static void read(InputStream stream, VideoCodec expected, ChildListener listener) throws IOException {
        DataInputStream in = new DataInputStream(stream);
        in.readFully(new byte[64]);
        int codec = in.readInt();
        if (codec != codecNumber(expected)) {
            throw new IOException("scrcpy-server sends video codec 0x" + Integer.toHexString(codec)
                + ". Expected 0x" + Integer.toHexString(codecNumber(expected)) + ".");
        }
        while (true) {
            ScrcpyPacket packet;
            try {
                packet = ScrcpyPacket.read(in, LIMIT, "video");
            } catch (EOFException e) {
                return;
            }
            if (packet.isSize) {
                if (packet.width <= 0 || packet.width > LARGEST_SIDE || packet.height <= 0 || packet.height > LARGEST_SIDE) {
                    throw new IOException("scrcpy-server sends a picture of " + packet.width + " x " + packet.height
                        + ". Expected sides of 1 to " + LARGEST_SIDE + ".");
                }
                listener.videoSize(packet.width, packet.height);
            } else if (packet.isSetup) {
                listener.videoConfig(packet.data);
            } else {
                listener.videoFrame(packet.timeUs, packet.isKeyFrame, packet.data);
            }
        }
    }
}
