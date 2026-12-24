package dev.mirror.helper;

/** A picture of an app for the Mac: a JPEG that holds up pings and input for a few ms at most. */
final class SmallPicture {
    static final int LARGEST_BYTES = 48 * 1024;
    /** Longest side in pixels and JPEG quality, best first. */
    private static final int[][] STEPS = {{800, 80}, {800, 60}, {560, 60}, {400, 40}};

    final int width;
    final int height;
    final byte[] jpeg;

    private SmallPicture(int width, int height, byte[] jpeg) {
        this.width = width;
        this.height = height;
        this.jpeg = jpeg;
    }

    interface Encoder {
        byte[] jpeg(int width, int height, int quality);
    }

    /** The best one that is small enough, or null when none is. */
    static SmallPicture of(int width, int height, Encoder encoder) {
        int longest = Math.max(width, height);
        if (Math.min(width, height) < 1) return null;
        for (int[] step : STEPS) {
            int side = Math.min(step[0], longest);
            int w = Math.max(1, Math.round((float) width * side / longest));
            int h = Math.max(1, Math.round((float) height * side / longest));
            byte[] jpeg = encoder.jpeg(w, h, step[1]);
            if (jpeg.length <= LARGEST_BYTES) return new SmallPicture(w, h, jpeg);
        }
        return null;
    }
}
