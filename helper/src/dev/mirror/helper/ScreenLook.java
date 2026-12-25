package dev.mirror.helper;

import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Rect;
import android.os.Bundle;
import android.os.ParcelFileDescriptor;
import android.view.DisplayCutout;
import android.view.RoundedCorner;
import dev.mirror.link.LinkMessages.PhoneScreen;
import dev.mirror.link.LinkMessages.PhoneWallpaper;
import java.io.ByteArrayOutputStream;
import java.io.FileDescriptor;
import java.io.IOException;

/** Reads what the phone looks like, for the Mac's own drawing. Tried on Android 17 (spike S13). */
final class ScreenLook {
    private static final String WALLPAPER = "android.app.IWallpaperManager";
    private static final int HOME_WALLPAPER = 1;
    private static final int OWNER = 0;
    /** Sharp enough for Mac Home on Retina displays. */
    private static final int WIDTH = 1080;
    /** Best first. Over the link a picture holds up pings, so a large one gets less quality. */
    private static final int[] QUALITIES = {85, 70, 50, 30};
    private static final int MOST_BYTES = 512 * 1024;

    private ScreenLook() {}

    /** A part that this Android version does not tell is left out. */
    static LookLine read() {
        PhoneScreen screen = OwnScreen.read();
        if (screen == null) throw new UnsupportedOperationException("This Android version does not tell the size of its screen.");
        int corner = -1;
        int[] hole = null;
        try {
            Object displays = Hidden.callStatic("android.hardware.display.DisplayManagerGlobal", "getInstance");
            Object info = Hidden.call(displays, "getDisplayInfo", new Class<?>[] {int.class}, 0);
            Object corners = Hidden.field(info, "roundedCorners");
            if (corners != null) {
                RoundedCorner top = (RoundedCorner) Hidden.call(corners, "getRoundedCorner", new Class<?>[] {int.class}, RoundedCorner.POSITION_TOP_LEFT);
                corner = top == null ? 0 : top.getRadius();
            }
            // Held sideways, the hole is not at the top. The next look finds it.
            DisplayCutout cutout = (DisplayCutout) Hidden.field(info, "displayCutout");
            Rect top = cutout == null ? null : cutout.getBoundingRectTop();
            if (top != null && !top.isEmpty()) hole = new int[] {top.left, top.top, top.right, top.bottom};
        } catch (RuntimeException e) {
            Trace.log("No corners of the screen", e);
        }
        byte[] wallpaper = null;
        try {
            wallpaper = wallpaper(screen);
        } catch (IOException | RuntimeException e) {
            Trace.log("No wallpaper", e);
        }
        return new LookLine(screen.dpi, corner, hole, wallpaper);
    }

    /** For a Mac that has the wallpaper with the number known, or none when that is 0. */
    static PhoneWallpaper wallpaper(long known) {
        long number = number();
        PhoneWallpaper same = new PhoneWallpaper(number, false, new byte[0]);
        if (number != 0 && number == known) return same;
        try {
            PhoneScreen screen = OwnScreen.read();
            if (screen == null) return same;
            byte[] jpeg = wallpaper(screen);
            return new PhoneWallpaper(number, true, jpeg == null ? new byte[0] : jpeg);
        } catch (IOException | RuntimeException | OutOfMemoryError e) {
            Trace.log("No wallpaper", e);
            return same;
        }
    }

    /** Android's number of the home screen's wallpaper, or 0 when it does not tell. */
    private static long number() {
        try {
            int id = (int) Hidden.call(service(), "getWallpaperIdForUser", new Class<?>[] {int.class, int.class}, HOME_WALLPAPER, OWNER);
            return Math.max(0, id);
        } catch (RuntimeException e) {
            Trace.log("No number of the wallpaper", e);
            return 0;
        }
    }

    private static Object service() {
        return AndroidService.find("wallpaper", WALLPAPER);
    }

    /** JPEG of the home screen's wallpaper in the screen's shape. Null for a live one. */
    private static byte[] wallpaper(PhoneScreen screen) throws IOException {
        Class<?>[] types = {String.class, String.class, Hidden.type("android.app.IWallpaperManagerCallback"), int.class, Bundle.class,
            int.class, boolean.class};
        try (ParcelFileDescriptor file = (ParcelFileDescriptor) Hidden.call(service(), "getWallpaperWithFeature", types,
                "com.android.shell", null, null, HOME_WALLPAPER, new Bundle(), OWNER, true)) {
            if (file == null) return null;
            return shrunk(file.getFileDescriptor(), screen);
        }
    }

    private static byte[] shrunk(FileDescriptor file, PhoneScreen screen) throws IOException {
        BitmapFactory.Options options = new BitmapFactory.Options();
        options.inJustDecodeBounds = true;
        BitmapFactory.decodeFileDescriptor(file, null, options);
        if (options.outWidth <= 0 || options.outHeight <= 0) return null;
        int[] all = LookLine.middle(options.outWidth, options.outHeight, screen.width, screen.height);
        options.inJustDecodeBounds = false;
        options.inSampleSize = LookLine.shrink(all[2] - all[0], WIDTH);
        Bitmap picture = BitmapFactory.decodeFileDescriptor(file, null, options);
        if (picture == null) return null;
        int[] part = LookLine.middle(picture.getWidth(), picture.getHeight(), screen.width, screen.height);
        Bitmap cut = Bitmap.createBitmap(picture, part[0], part[1], part[2] - part[0], part[3] - part[1]);
        int width = Math.min(WIDTH, cut.getWidth());
        Bitmap small = Bitmap.createScaledBitmap(cut, width, Math.max(1, (int) ((long) cut.getHeight() * width / cut.getWidth())), true);
        for (int quality : QUALITIES) {
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            if (small.compress(Bitmap.CompressFormat.JPEG, quality, out) && out.size() <= MOST_BYTES) return out.toByteArray();
        }
        throw new IOException("The wallpaper is larger than " + MOST_BYTES + " bytes, also with the least quality.");
    }
}
