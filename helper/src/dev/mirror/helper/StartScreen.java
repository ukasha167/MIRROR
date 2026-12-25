package dev.mirror.helper;

import android.content.Context;
import android.content.pm.ActivityInfo;
import android.content.pm.PackageManager;
import android.content.res.Configuration;
import android.content.res.TypedArray;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.drawable.ColorDrawable;
import android.graphics.drawable.Drawable;

/**
 * The colour behind the icon that Android shows while an app starts. The Mac paints the same one until the first
 * picture of the app is there. SystemUI chooses it in SplashscreenContentDrawer.
 */
final class StartScreen {
    private static final int[] WANTED = {android.R.attr.windowSplashScreenBackground, android.R.attr.windowBackground};
    private static final int LIGHT = Color.WHITE;
    private static final int DARK = 0xFF121212;

    private StartScreen() {}

    /** ARGB, never transparent. */
    static long colour(Context system, ActivityInfo activity, boolean dark) {
        int colour = 0;
        try {
            colour = read(themed(system, activity, dark));
        } catch (PackageManager.NameNotFoundException | RuntimeException e) {
            Trace.log("No start colour", e);
        }
        if (Color.alpha(colour) < 255) colour = dark ? DARK : LIGHT;
        return colour & 0xFFFFFFFFL;
    }

    private static Context themed(Context system, ActivityInfo activity, boolean dark) throws PackageManager.NameNotFoundException {
        Context app = system.createPackageContext(activity.packageName, Context.CONTEXT_RESTRICTED);
        Configuration wanted = new Configuration(app.getResources().getConfiguration());
        wanted.uiMode = wanted.uiMode & ~Configuration.UI_MODE_NIGHT_MASK
            | (dark ? Configuration.UI_MODE_NIGHT_YES : Configuration.UI_MODE_NIGHT_NO);
        Context themed = app.createConfigurationContext(wanted);
        themed.setTheme(activity.getThemeResource());
        return themed;
    }

    private static int read(Context themed) {
        TypedArray values = themed.obtainStyledAttributes(WANTED);
        try {
            int splash = values.getColor(0, 0);
            if (splash != 0) return splash;
            Drawable background = values.getDrawable(1);
            if (background == null) return 0;
            return background instanceof ColorDrawable ? ((ColorDrawable) background).getColor() : middle(background);
        } finally {
            values.recycle();
        }
    }

    private static int middle(Drawable picture) {
        Bitmap small = Bitmap.createBitmap(9, 9, Bitmap.Config.ARGB_8888);
        try {
            picture.setBounds(0, 0, 9, 9);
            picture.draw(new Canvas(small));
            return small.getPixel(1, 1);
        } finally {
            small.recycle();
        }
    }
}
