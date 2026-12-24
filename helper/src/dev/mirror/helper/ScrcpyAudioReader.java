package dev.mirror.helper;

import dev.mirror.link.LinkMessages.AudioCodec;
import dev.mirror.link.LinkMessages.Channel;
import java.io.DataInputStream;
import java.io.EOFException;
import java.io.IOException;
import java.io.InputStream;

/**
 * Reads the sound socket of scrcpy-server.
 *
 * <pre>
 * Bytes     Field   Meaning
 * 0 to 3    u32     Codec: "opus" or, with a zero in front, "raw", in ASCII.
 *                   0: the phone cannot capture sound. 1: the setup failed.
 * 4 on              Packets, see ScrcpyPacket. "raw" has no setup packet.
 * </pre>
 *
 * scrcpy always captures 48 kHz stereo. "raw" is signed 16-bit PCM, little-endian, left first.
 */
final class ScrcpyAudioReader {
    static final int SAMPLE_RATE = 48000;
    static final int CHANNELS = 2;
    private static final int OPUS = 0x6f707573;
    private static final int RAW = 0x00726177;
    /** AudioPacket adds 12 bytes to the data. */
    private static final int LIMIT = Channel.AUDIO.limit - 16;

    private ScrcpyAudioReader() {}

    /** Reads until the stream ends. */
    static void read(InputStream stream, AudioCodec expected, ChildListener listener) throws IOException {
        DataInputStream in = new DataInputStream(stream);
        int codec = in.readInt();
        if (codec == 0 || codec == 1) {
            listener.audioConfig(AudioCodec.NONE, new byte[0]);
            return;
        }
        int wanted = expected == AudioCodec.OPUS ? OPUS : RAW;
        if (codec != wanted) {
            throw new IOException("scrcpy-server sends sound codec 0x" + Integer.toHexString(codec)
                + ". Expected 0x" + Integer.toHexString(wanted) + ".");
        }
        if (expected == AudioCodec.PCM) listener.audioConfig(AudioCodec.PCM, new byte[0]);
        while (true) {
            ScrcpyPacket packet;
            try {
                packet = ScrcpyPacket.read(in, LIMIT, "sound");
            } catch (EOFException e) {
                return;
            }
            if (packet.isSetup) listener.audioConfig(expected, packet.data);
            else if (!packet.isSize) listener.audioPacket(packet.timeUs, packet.data);
        }
    }
}
