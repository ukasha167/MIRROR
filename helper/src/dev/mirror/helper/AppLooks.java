package dev.mirror.helper;

import android.content.Context;
import android.content.pm.ApplicationInfo;
import android.content.pm.PackageManager;
import android.os.Looper;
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

    private static Context system;

    /** Made once: each new ActivityThread would take the place of the one before. */
    static synchronized Context systemContext() throws ReflectiveOperationException {
        if (system == null) system = newSystemContext();
        return system;
    }

    private static Context newSystemContext() throws ReflectiveOperationException {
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

    /** A full square, which the Mac cuts to the phone's shape. */
    byte[] icon(String packageName) {
        ApplicationInfo app = app(packageName);
        if (app == null) return NONE;
        try {
            return IconArt.square(app.loadIcon(packages), ICON_PIXELS, LARGEST_ICON_BYTES);
        } catch (RuntimeException | OutOfMemoryError | StackOverflowError e) {
            // An app may hold any drawable, also one that fails or is too large.
            return NONE;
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
