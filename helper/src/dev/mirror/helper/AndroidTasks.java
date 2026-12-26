package dev.mirror.helper;

import android.app.ActivityOptions;
import android.content.ComponentName;
import android.content.Intent;
import android.os.Bundle;
import dev.mirror.link.ShareChannel;
import java.util.ArrayList;
import java.util.List;

/**
 * Tasks through Android's hidden calls, as the shell user. Read and tried on Android 17. Where a call has
 * another name or form, UnsupportedOperationException tells the caller.
 */
final class AndroidTasks implements AppTasks {
    private static final String SHELL = "com.android.shell";
    private static final ComponentName MIRROR_HOME = ComponentName.unflattenFromString(HomeLauncher.COMPONENT);
    private static final ComponentName CORNER = ComponentName.unflattenFromString(ShareChannel.CORNER);
    private static final String CHANGE = "android.window.WindowContainerTransaction";
    private static final int PHONE_DISPLAY = 0;
    /** An app that has ended. Android can start it again where it was. */
    private static final int NO_DISPLAY = -1;
    private static final int RECENT_IGNORE_UNAVAILABLE = 2;
    private static final int OWNER = 0;
    /** Home, Recents, the assistant and dreams have higher numbers. */
    private static final int ACTIVITY_TYPE_STANDARD = 1;
    private static final int MOST_TASKS = 200;
    private static final long ANY_SNAPSHOT = -1;
    private static final int ANY_RESOLUTION = 3;

    private Object activityTasks;
    private Object snapshots;
    private AppLooks looks;

    @Override
    public List<App> on(int displayId) {
        List<App> apps = new ArrayList<>();
        boolean covered = false;
        for (Object info : tasks(displayId)) {
            // Checked here too: a task of another display must never pass, whatever the filter does.
            if ((int) Hidden.field(info, "displayId") != displayId) continue;
            String app = app(info);
            boolean visible = (boolean) Hidden.field(info, "isVisible");
            // While Home comes up, Android still calls the app under it visible.
            if (app == null) covered |= visible;
            else apps.add(app(info, app, visible && !covered));
        }
        return apps;
    }

    @Override
    public List<App> onPhone() {
        Object recent = Hidden.call(activityTasks(), "getRecentTasks", new Class<?>[] {int.class, int.class, int.class},
            MOST_TASKS, RECENT_IGNORE_UNAVAILABLE, OWNER);
        List<App> apps = new ArrayList<>();
        for (Object info : (List<?>) Hidden.call(recent, "getList")) {
            int display = (int) Hidden.field(info, "displayId");
            String app = app(info);
            if (app != null && (display == PHONE_DISPLAY || display == NO_DISPLAY)) apps.add(app(info, app, false));
        }
        return apps;
    }

    private static App app(Object info, String packageName, boolean visible) {
        return new App((int) Hidden.field(info, "taskId"), packageName, visible, (long) Hidden.field(info, "lastActiveTime"));
    }

    /** The package name of a task's app. Null for launchers, Mirror Home and other parts of the system. */
    static String app(Object info) {
        ComponentName base = base(info);
        boolean isApp = (int) Hidden.call(info, "getActivityType") <= ACTIVITY_TYPE_STANDARD && base != null && !MIRROR_HOME.equals(base);
        return isApp ? base.getPackageName() : null;
    }

    static boolean isMirrorHome(Object info) {
        return MIRROR_HOME.equals(base(info));
    }

    private static ComponentName base(Object info) {
        ComponentName base = (ComponentName) Hidden.field(info, "baseActivity");
        return base == null ? ((Intent) Hidden.field(info, "baseIntent")).getComponent() : base;
    }

    /** What Android tells about each task. Top first. The corner for drags is always on top and nobody's app. */
    List<?> tasks(int displayId) {
        List<Object> tasks = new ArrayList<>();
        for (Object info : all(displayId)) if (!CORNER.equals(base(info))) tasks.add(info);
        return tasks;
    }

    /** The task of the corner on this display, or null. */
    Object corner(int displayId) {
        for (Object info : all(displayId)) {
            if ((int) Hidden.field(info, "displayId") == displayId && CORNER.equals(base(info))) return info;
        }
        return null;
    }

    void keepOnTop(Object info) {
        Object change = Hidden.create(CHANGE);
        Object token = Hidden.field(info, "token");
        Hidden.call(change, "setAlwaysOnTop", new Class<?>[] {Hidden.type("android.window.WindowContainerToken"), boolean.class}, token, true);
        reorder(change, token, true);
        apply(change);
    }

    private List<?> all(int displayId) {
        return (List<?>) Hidden.call(activityTasks(), "getTasks", new Class<?>[] {int.class, boolean.class, boolean.class, int.class},
            MOST_TASKS, false, false, displayId);
    }

    @Override
    public String label(String packageName) {
        return looks().label(packageName);
    }

    @Override
    public byte[] icon(String packageName) {
        return looks().icon(packageName);
    }

    @Override
    public void takePicture(int task) {
        // Kept by Android, in high resolution, without the decorations of a window.
        Object taken = Hidden.call(snapshots(), "takeTaskSnapshot",
            new Class<?>[] {int.class, boolean.class, boolean.class, boolean.class}, task, true, false, false);
        if (taken != null) TaskSnapshotPicture.close(taken);
    }

    @Override
    public boolean hasPicture(int task) {
        Object kept = kept(task);
        if (kept == null) return false;
        try {
            return TaskSnapshotPicture.isReal(kept);
        } finally {
            TaskSnapshotPicture.close(kept);
        }
    }

    @Override
    public SmallPicture picture(int task) {
        Object kept = kept(task);
        if (kept == null) return null;
        try {
            return TaskSnapshotPicture.isReal(kept) ? TaskSnapshotPicture.read(kept) : null;
        } finally {
            TaskSnapshotPicture.close(kept);
        }
    }

    private Object kept(int task) {
        return Hidden.call(snapshots(), "getTaskSnapshot", new Class<?>[] {int.class, long.class, int.class},
            task, ANY_SNAPSHOT, ANY_RESOLUTION);
    }

    /**
     * A change without a transition. moveTaskToFront would slide the app in over the phone's wallpaper, whatever
     * its options say (seen on Android 17), and the Mac moves the app itself.
     */
    @Override
    public void bringToFront(int task) {
        for (Object info : tasks(NO_DISPLAY)) {
            if ((int) Hidden.field(info, "taskId") != task) continue;
            Object change = Hidden.create(CHANGE);
            reorder(change, Hidden.field(info, "token"), true);
            apply(change);
            return;
        }
    }

    @Override
    public void bringHere(int task, int displayId) {
        // An app that runs moves without Android's animation, which would show the phone's wallpaper around it.
        if (runsOnPhone(task)) {
            Hidden.call(activityTasks(), "moveRootTaskToDisplay", new Class<?>[] {int.class, int.class}, task, displayId);
            bringToFront(task);
        } else {
            openFromRecents(task, displayId);
        }
        // Android puts its own launcher under the app, so over Mirror Home. The user would see it after the app.
        Object change = Hidden.create(CHANGE);
        boolean hasLauncher = false;
        for (Object info : tasks(displayId)) {
            if ((int) Hidden.field(info, "displayId") != displayId || app(info) != null || isMirrorHome(info)) continue;
            reorder(change, Hidden.field(info, "token"), false);
            hasLauncher = true;
        }
        if (hasLauncher) apply(change);
    }

    private boolean runsOnPhone(int task) {
        for (Object info : tasks(PHONE_DISPLAY)) if ((int) Hidden.field(info, "taskId") == task) return true;
        return false;
    }

    /** As the phone's own Recents do it. It also starts an app that has ended. */
    private void openFromRecents(int task, int displayId) {
        Bundle options = ActivityOptions.makeBasic().setLaunchDisplayId(displayId).toBundle();
        Hidden.call(activityTasks(), "startActivityFromRecents", new Class<?>[] {int.class, Bundle.class}, task, options);
    }

    private static void reorder(Object change, Object token, boolean toFront) {
        Hidden.call(change, "reorder", new Class<?>[] {Hidden.type("android.window.WindowContainerToken"), boolean.class}, token, toFront);
    }

    @Override
    public void end(int task) {
        Object removed = Hidden.call(activityTasks(), "removeTask", new Class<?>[] {int.class}, task);
        if (!Boolean.TRUE.equals(removed)) throw new IllegalStateException("Android did not end the app.");
    }

    @Override
    public void sendToPhone(int task, int displayId) {
        Object token = null;
        for (Object info : tasks(displayId)) if ((int) Hidden.field(info, "taskId") == task) token = Hidden.field(info, "token");
        if (token == null) return;
        // Both before the move, so that a missing call leaves the task where it is.
        Object change = Hidden.create(CHANGE);
        reorder(change, token, false);
        windowOrganizer();
        Hidden.call(activityTasks(), "moveRootTaskToDisplay", new Class<?>[] {int.class, int.class}, task, PHONE_DISPLAY);
        apply(change);
    }

    /**
     * An app that moves while Android still animates it keeps its picture on the old display, and is black on the
     * new one. So this waits, 5 s at most, until nothing moves.
     */
    void openOnPhone(int task) {
        try {
            Hidden.call(AndroidService.find("window", "android.view.IWindowManager"), "syncInputTransactions", new Class<?>[] {boolean.class}, true);
        } catch (UnsupportedOperationException e) {
            Trace.log("No wait for the end of an animation", e);
        }
        openFromRecents(task, PHONE_DISPLAY);
    }

    /** Applies a WindowContainerTransaction. */
    void apply(Object change) {
        Hidden.call(windowOrganizer(), "applyTransaction", new Class<?>[] {change.getClass()}, change);
    }

    private Object windowOrganizer() {
        return Hidden.call(activityTasks(), "getWindowOrganizerController");
    }

    synchronized Object activityTasks() {
        if (activityTasks == null) activityTasks = Hidden.callStatic("android.app.ActivityTaskManager", "getService");
        return activityTasks;
    }

    private synchronized Object snapshots() {
        if (snapshots == null) snapshots = Hidden.call(activityTasks(), "getTaskSnapshotManager");
        return snapshots;
    }

    private synchronized AppLooks looks() {
        if (looks == null) looks = AppLooks.create();
        return looks;
    }
}
