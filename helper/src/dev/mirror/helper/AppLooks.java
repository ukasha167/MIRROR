package dev.mirror.helper;

import android.content.Context;
import android.content.pm.ApplicationInfo;
import android.content.pm.PackageManager;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.drawable.Drawable;
import android.os.Looper;
import java.io.ByteArrayOutputStream;
import java.lang.reflect.Constructor;
import java.lang.reflect.Field;
import java.lang.reflect.Method;

/** Names and icons of apps. Reading them needs a Context, which a program without an app has to make. */
final class AppLooks {
    private static final int ICON_PIXELS = 96;
    private static final int LARGEST_ICON_BYTES = 20 * 1024;
    private static final byte[] NONE = {};

    private final PackageManager packages;

    private AppLooks(PackageManager packages) {
        this.packages = packages;
    }

    /** Without a Context the names are package names, and there are no icons. */
    static AppLooks create() {
        try {
            return new AppLooks(systemContext().getPackageManager());
        } catch (ReflectiveOperationException | RuntimeException e) {
            Trace.log("No names and icons of apps", e);
            return new AppLooks(null);
        }
    }

    private static Context systemContext() throws ReflectiveOperationException {
        // ActivityThread makes a Handler, which needs a Looper. Nothing ever waits for its messages.
        if (Looper.myLooper() == null) Looper.prepare();
        Class<?> type = Class.forName("android.app.ActivityThread");
        Constructor<?> constructor = type.getDeclaredConstructor();
        constructor.setAccessible(true);
        Object thread = constructor.newInstance();
        Field current = type.getDeclaredField("sCurrentActivityThread");
        current.setAccessible(true);
        current.set(null, thread);
        Field system = type.getDeclaredField("mSystemThread");
        system.setAccessible(true);
        system.setBoolean(thread, true);
        Method context = type.getDeclaredMethod("getSystemContext");
        context.setAccessible(true);
        return (Context) context.invoke(thread);
    }

    String label(String packageName) {
        ApplicationInfo app = app(packageName);
        if (app == null) return packageName;
        String label = app.loadLabel(packages).toString().trim();
        return label.isEmpty() ? packageName : label;
    }

    byte[] icon(String packageName) {
        ApplicationInfo app = app(packageName);
        if (app == null) return NONE;
        Bitmap bitmap = Bitmap.createBitmap(ICON_PIXELS, ICON_PIXELS, Bitmap.Config.ARGB_8888);
        try {
            Drawable icon = app.loadIcon(packages);
            icon.setBounds(0, 0, ICON_PIXELS, ICON_PIXELS);
            icon.draw(new Canvas(bitmap));
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            bitmap.compress(Bitmap.CompressFormat.PNG, 100, out);
            return out.size() <= LARGEST_ICON_BYTES ? out.toByteArray() : NONE;
        } catch (RuntimeException | OutOfMemoryError | StackOverflowError e) {
            // An app may hold any drawable, also one that fails or is too large.
            return NONE;
        } finally {
            bitmap.recycle();
        }
    }

    private ApplicationInfo app(String packageName) {
        if (packages == null) return null;
        try {
            return packages.getApplicationInfo(packageName, 0);
        } catch (PackageManager.NameNotFoundException | RuntimeException e) {
            // Gone in the meantime, or in the work profile.
            return null;
        }
    }
}
