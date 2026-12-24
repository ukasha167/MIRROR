package dev.mirror.helper;

import java.util.Base64;

/** The answer to look: one line of JSON. Holds no Android class, so that tests can run anywhere. */
final class LookLine {
    final int dpi;
    /** Radius of the screen's corners in pixels, or -1. */
    final int corner;
    /** Left, top, right and bottom of the camera hole in pixels, or null. */
    final int[] hole;
    /** JPEG, or null for a live wallpaper. */
    final byte[] wallpaper;

    LookLine(int dpi, int corner, int[] hole, byte[] wallpaper) {
        this.dpi = dpi;
        this.corner = corner;
        this.hole = hole;
        this.wallpaper = wallpaper;
    }

    String json() {
        StringBuilder line = new StringBuilder("{\"dpi\":").append(dpi);
        if (corner >= 0) line.append(",\"corner\":").append(corner);
        if (hole != null) {
            line.append(",\"hole\":[").append(hole[0]).append(',').append(hole[1]).append(',').append(hole[2]).append(',').append(hole[3]).append(']');
        }
        if (wallpaper != null) line.append(",\"wallpaper\":\"").append(Base64.getEncoder().encodeToString(wallpaper)).append('"');
        return line.append('}').toString();
    }

    /**
     * The part of a wallpaper that a screen shows: its middle, in the screen's shape. Left, top, right, bottom.
     * Android moves a wide wallpaper with the pages of the launcher, so the middle is a guess.
     */
    static int[] middle(int width, int height, int screenWidth, int screenHeight) {
        long wide = (long) width * screenHeight;
        long tall = (long) height * screenWidth;
        int partWidth = wide > tall ? Math.max(1, (int) (tall / screenHeight)) : width;
        int partHeight = wide > tall ? height : Math.max(1, (int) (wide / screenWidth));
        int left = (width - partWidth) / 2;
        int top = (height - partHeight) / 2;
        return new int[] {left, top, left + partWidth, top + partHeight};
    }

    /** The largest power of two by which a picture may shrink and still be at least this wide. */
    static int shrink(int width, int wanted) {
        int factor = 1;
        while (width / (factor * 2) >= wanted) factor *= 2;
        return factor;
    }
}
