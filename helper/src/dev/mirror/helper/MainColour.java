package dev.mirror.helper;

import java.util.HashMap;
import java.util.Map;

/** The colour that covers most of a picture. Holds no Android class, so that tests can run anywhere. */
final class MainColour {
    /** Colours that differ only in the lower four bits of each part count as one. */
    private static final int COARSE = 0xF0F0F0F0;

    private MainColour() {}

    /** One of the ARGB pixels, or 0 without any. */
    static int of(int[] pixels) {
        Map<Integer, Integer> counts = new HashMap<>();
        int best = 0;
        int most = 0;
        for (int pixel : pixels) {
            int count = counts.merge(pixel & COARSE, 1, Integer::sum);
            if (count > most) {
                most = count;
                best = pixel;
            }
        }
        return best;
    }
}
