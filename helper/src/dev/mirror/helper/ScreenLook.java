package dev.mirror.helper;

import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Rect;
import android.os.Bundle;
import android.os.IBinder;
import android.os.ParcelFileDescriptor;
import android.view.DisplayCutout;
import android.view.RoundedCorner;
import dev.mirror.link.LinkMessages.PhoneScreen;
import java.io.ByteArrayOutputStream;
import java.io.FileDescriptor;
import java.io.IOException;

/** Reads what the phone looks like, for the Mac's own drawing. Tried on Android 17 (spike S13). */
final class ScreenLook {
    private static final String WALLPAPER = "android.app.IWallpaperManager";
    private static final int HOME_WALLPAPER = 1;
    private static final int OWNER = 0;
    /** The Mac shows it blurred, so half of a phone's pixels are plenty. */
    private static final int WIDTH = 540;
    private static final int QUALITY = 85;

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

    /** JPEG of the home screen's wallpaper in the screen's shape. Null for a live one. */
    private static byte[] wallpaper(PhoneScreen screen) throws IOException {
        IBinder binder = (IBinder) Hidden.callStatic("android.os.ServiceManager", "getService", new Class<?>[] {String.class}, "wallpaper");
        Object service = Hidden.callStatic(WALLPAPER + "$Stub", "asInterface", new Class<?>[] {IBinder.class}, binder);
        Class<?>[] types = {String.class, String.class, Hidden.type("android.app.IWallpaperManagerCallback"), int.class, Bundle.class,
            int.class, boolean.class};
        try (ParcelFileDescriptor file = (ParcelFileDescriptor) Hidden.call(service, "getWallpaperWithFeature", types,
                "com.android.shell", null, null, HOME_WALLPAPER, new Bundle(), OWNER, true)) {
            if (file == null) return null;
            return shrunk(file.getFileDescriptor(), screen);
        }
    }

    private static byte[] shrunk(FileDescriptor file, PhoneScreen screen) {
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
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        return small.compress(Bitmap.CompressFormat.JPEG, QUALITY, out) ? out.toByteArray() : null;
    }
}
