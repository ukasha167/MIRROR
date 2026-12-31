package dev.mirror.helper;

import android.app.ActivityOptions;
import android.content.Intent;
import android.graphics.Rect;
import android.os.Bundle;
import android.os.IBinder;
import dev.mirror.link.ShareChannel;

/**
 * Starts the app's small window in the corner of a display. A drag of the Mac starts there, and one of the phone
 * ends there.
 *
 * Its task lies beyond the edge but for 2 x 2 pixels. Android makes every task at least 220 dp wide and keeps
 * touches in it away from the apps below, whatever its window takes.
 */
final class AndroidCorner {
    static final int VISIBLE = 2;
    private static final int SIDE = 600;
    private static final int WINDOWING_MODE_MULTI_WINDOW = 6;
    private static final int LOOKS = 10;
    private static final long PAUSE_MS = 150;

    private final AndroidTasks tasks;

    AndroidCorner(AndroidTasks tasks) {
        this.tasks = tasks;
    }

    boolean isOpen(int display) {
        return tasks.corner(display) != null;
    }

    void open(int display) {
        ActivityOptions options = ActivityOptions.makeBasic().setLaunchDisplayId(display);
        options.setLaunchBounds(new Rect(VISIBLE - SIDE, VISIBLE - SIDE, VISIBLE, VISIBLE));
        Hidden.call(options, "setLaunchWindowingMode", new Class<?>[] {int.class}, WINDOWING_MODE_MULTI_WINDOW);
        Hidden.call(options, "setTaskAlwaysOnTop", new Class<?>[] {boolean.class}, true);
        String[] name = ShareChannel.CORNER.split("/");
        // One for each display.
        Intent intent = new Intent().setClassName(name[0], name[0] + name[1])
            .setData(android.net.Uri.parse("mirror-corner:" + display))
            .setFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_NO_ANIMATION);
        start(intent, options);
        Object info = tasks.corner(display);
        if (info != null) tasks.keepOnTop(info);
        giveFocusBack(display, false);
    }

    void start(Intent intent, ActivityOptions options) {
        String type = intent.getType();
        int result = (int) Hidden.call(tasks.activityTasks(), "startActivity",
            new Class<?>[] {Hidden.type("android.app.IApplicationThread"), String.class, String.class, Intent.class, String.class,
                IBinder.class, String.class, int.class, int.class, Hidden.type("android.app.ProfilerInfo"), Bundle.class},
            null, "com.android.shell", null, intent, type, null, null, 0, 0, null, options.toBundle());
        if (result < 0) throw new IllegalStateException("Android did not start " + intent.getAction() + ": " + result);
    }

    /**
     * The first app that starts after the corner covers it, although Android calls the corner always on top (seen on
     * Android 17). Once it is raised over an app, it stays above all others.
     */
    void raise(int display) {
        Object corner = tasks.corner(display);
        if (corner == null) return;
        if ((boolean) Hidden.field(corner, "isVisible")) {
            // An app that ends or goes behind the others leaves the focus to the corner, which is always on top.
            if ((boolean) Hidden.field(corner, "isFocused")) giveFocusBack(display, true);
            return;
        }
        boolean hasApp = false;
        for (Object info : tasks.tasks(display)) hasApp |= (boolean) Hidden.field(info, "isVisible");
        if (!hasApp) return;
        tasks.keepOnTop(corner);
        giveFocusBack(display, false);
    }

    /** Its task takes the focus when it starts, and typing would go nowhere. `had`: it has the focus already. */
    private void giveFocusBack(int display, boolean had) {
        for (int i = 0; i < LOOKS; i++) {
            try {
                Thread.sleep(PAUSE_MS);
            } catch (InterruptedException e) {
                return;
            }
            Object corner = tasks.corner(display);
            if (corner == null) return;
            boolean isFocused = (boolean) Hidden.field(corner, "isFocused");
            if (isFocused ? focusTop(display) : had) return;
        }
    }

    /**
     * Android also brings the task with the focus to the front. While an app opens, the one that the user still sees is
     * under it, and would cover it. So only the topmost task gets the focus, and only once it is visible.
     */
    private boolean focusTop(int display) {
        for (Object info : tasks.tasks(display)) {
            if ((int) Hidden.field(info, "displayId") != display) continue;
            if (!(boolean) Hidden.field(info, "isVisible")) return false;
            Hidden.call(tasks.activityTasks(), "setFocusedTask", new Class<?>[] {int.class}, (int) Hidden.field(info, "taskId"));
            return true;
        }
        return false;
    }
}
