package dev.mirror.helper;

import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Matrix;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.drawable.AdaptiveIconDrawable;
import android.graphics.drawable.Drawable;
import java.io.ByteArrayOutputStream;
import java.io.IOException;

/** Draws the icons of apps as full squares. The Mac cuts them to the phone's shape and lets them grow into apps. */
final class IconArt {
    /** An adaptive icon's layers are 108 dp wide, and 72 dp of them can be seen. */
    private static final float LAYER = 108f / 72f;
    /** An icon from before Android 8 stands on white, small enough for a circle. */
    private static final float OLD_ICON = 0.7f;
    private static final int SHAPE_PIXELS = 1_000;
    /** Android's own shape when nothing else is set: a square with small corners. */
    private static final int USUAL_CORNER = 80;

    private IconArt() {}

    /** Empty when the PNG would be larger than most bytes. */
    static byte[] square(Drawable icon, int pixels, int most) {
        Bitmap bitmap = Bitmap.createBitmap(pixels, pixels, Bitmap.Config.ARGB_8888);
        try {
            Canvas canvas = new Canvas(bitmap);
            canvas.drawColor(Color.WHITE);
            if (icon instanceof AdaptiveIconDrawable) {
                AdaptiveIconDrawable layers = (AdaptiveIconDrawable) icon;
                draw(layers.getBackground(), canvas, pixels, LAYER);
                draw(layers.getForeground(), canvas, pixels, LAYER);
            } else {
                draw(icon, canvas, pixels, OLD_ICON);
            }
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            boolean done = bitmap.compress(Bitmap.CompressFormat.PNG, 100, out);
            return done && out.size() <= most ? out.toByteArray() : new byte[0];
        } finally {
            bitmap.recycle();
        }
    }

    /** In the middle, share times as wide as the canvas. */
    private static void draw(Drawable layer, Canvas canvas, int pixels, float share) {
        if (layer == null) return;
        int side = Math.round(pixels * share);
        int start = (pixels - side) / 2;
        layer.setBounds(start, start, start + side, start + side);
        layer.draw(canvas);
    }

    /** The corners of the phone's icon shape, in thousandths of the icon's side. */
    static int corner(SystemCommand command) {
        try {
            String path = command.run("/system/bin/cmd", "overlay", "lookup", "android", "android:string/config_icon_mask").trim();
            return IconShape.corner(shape(path));
        } catch (IOException | RuntimeException e) {
            Trace.log("No shape for icons", e);
            return USUAL_CORNER;
        }
    }

    /** A path as in SVG, in a square of 100 by 100. */
    private static IconShape.Shape shape(String text) {
        Path path = (Path) Hidden.callStatic("android.util.PathParser", "createPathFromPathData", new Class<?>[] {String.class}, text);
        if (path == null || path.isEmpty()) throw new IllegalStateException("The icon shape is no path.");
        Matrix larger = new Matrix();
        larger.setScale(SHAPE_PIXELS / 100f, SHAPE_PIXELS / 100f);
        path.transform(larger);
        Bitmap bitmap = Bitmap.createBitmap(SHAPE_PIXELS, SHAPE_PIXELS, Bitmap.Config.ALPHA_8);
        new Canvas(bitmap).drawPath(path, new Paint());
        return (x, y) -> Color.alpha(bitmap.getPixel((int) (x * SHAPE_PIXELS), (int) (y * SHAPE_PIXELS))) > 0;
    }
}
