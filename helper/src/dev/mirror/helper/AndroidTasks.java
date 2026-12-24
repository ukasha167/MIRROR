package dev.mirror.helper;

import android.content.ComponentName;
import android.content.Intent;
import android.os.Bundle;
import java.util.ArrayList;
import java.util.List;

/**
 * Tasks through Android's hidden calls, as the shell user. Read and tried on Android 17. Where a call has
 * another name or form, UnsupportedOperationException tells the caller.
 */
final class AndroidTasks implements AppTasks {
    private static final String SHELL = "com.android.shell";
    private static final ComponentName MIRROR_HOME = ComponentName.unflattenFromString(HomeLauncher.COMPONENT);
    private static final int PHONE_DISPLAY = 0;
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
            ComponentName base = (ComponentName) Hidden.field(info, "baseActivity");
            if (base == null) base = ((Intent) Hidden.field(info, "baseIntent")).getComponent();
            if ((int) Hidden.call(info, "getActivityType") > ACTIVITY_TYPE_STANDARD || MIRROR_HOME.equals(base)) {
                // While Home comes up, Android still calls the app under it visible.
                covered |= (boolean) Hidden.field(info, "isVisible");
            } else if (base != null) {
                boolean visible = !covered && (boolean) Hidden.field(info, "isVisible");
                apps.add(new App((int) Hidden.field(info, "taskId"), base.getPackageName(), visible));
            }
        }
        return apps;
    }

    /** Top first. */
    private List<?> tasks(int displayId) {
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

    @Override
    public void bringToFront(int task) {
        Hidden.call(activityTasks(), "moveTaskToFront",
            new Class<?>[] {Hidden.type("android.app.IApplicationThread"), String.class, int.class, int.class, Bundle.class},
            null, SHELL, task, 0, null);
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
        Object change = Hidden.create("android.window.WindowContainerTransaction");
        Hidden.call(change, "reorder", new Class<?>[] {Hidden.type("android.window.WindowContainerToken"), boolean.class}, token, false);
        Object organizer = Hidden.call(activityTasks(), "getWindowOrganizerController");
        Hidden.call(activityTasks(), "moveRootTaskToDisplay", new Class<?>[] {int.class, int.class}, task, PHONE_DISPLAY);
        Hidden.call(organizer, "applyTransaction", new Class<?>[] {change.getClass()}, change);
    }

    private synchronized Object activityTasks() {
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
