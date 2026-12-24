package dev.mirror.helper;

/** What look prints, and which part of a wallpaper it takes. Reading the phone itself needs a phone. */
public final class LookTest {
    private LookTest() {}

    public static void theLineHoldsWhatAndroidTold() {
        Check.equal("{\"dpi\":420,\"corner\":50,\"hole\":[490,0,599,108],\"wallpaper\":\"AQID\"}",
            new LookLine(420, 50, new int[] {490, 0, 599, 108}, new byte[] {1, 2, 3}).json());
        Check.equal("{\"dpi\":320}", new LookLine(320, -1, null, null).json());
    }

    public static void theMiddleOfAWallpaperHasTheShapeOfTheScreen() {
        // Wider than the screen, higher than the screen, and the same shape.
        Check.equal(new int[] {789, 0, 1785, 2160}, LookLine.middle(2574, 2160, 1080, 2340));
        Check.equal(new int[] {0, 1416, 1080, 3756}, LookLine.middle(1080, 5172, 1080, 2340));
        Check.equal(new int[] {0, 0, 540, 1170}, LookLine.middle(540, 1170, 1080, 2340));
        Check.equal(new int[] {4, 0, 5, 1}, LookLine.middle(10, 1, 1080, 2340));
    }

    public static void aPictureShrinksButNotBelowTheWantedWidth() {
        Check.equal(1, LookLine.shrink(1000, 540));
        Check.equal(2, LookLine.shrink(1080, 540));
        Check.equal(4, LookLine.shrink(4000, 540));
        Check.equal(1, LookLine.shrink(10, 540));
    }
}
