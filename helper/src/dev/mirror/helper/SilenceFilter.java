package dev.mirror.helper;

/**
 * Holds back silent sound. The phone captures without a pause, and receiving silence costs the
 * Mac more CPU than a still picture may.
 *
 * <pre>
 * Samples are 16-bit signed, little-endian: byte 0 is the low half, byte 1 the high half.
 * </pre>
 */
final class SilenceFilter {
    /** Sound stops after this much silence, so short gaps between notes go through. */
    private static final int SILENT_BYTES = ScrcpyAudioReader.SAMPLE_RATE * ScrcpyAudioReader.CHANNELS * 2;

    private int silentBytes;

    /** False when the packet should not be sent. A packet with any sound in it always passes whole. */
    boolean passes(byte[] pcm) {
        if (!isSilent(pcm)) {
            silentBytes = 0;
            return true;
        }
        if (silentBytes >= SILENT_BYTES) return false;
        silentBytes += pcm.length;
        return true;
    }

    /** True when every sample is -1, 0 or 1. Some phones add such noise to silence. */
    static boolean isSilent(byte[] pcm) {
        for (int i = 0; i + 1 < pcm.length; i += 2) {
            int sample = pcm[i + 1] << 8 | (pcm[i] & 0xff);
            if (sample < -1 || sample > 1) return false;
        }
        return true;
    }
}
