package dev.mirror.helper;

import android.app.ActivityManager;
import android.graphics.Insets;
import android.graphics.Rect;
import android.os.Binder;
import android.os.IBinder;
import android.view.WindowInsets;
import dev.mirror.link.LinkMessages.BackGesture;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.function.Consumer;
import java.util.function.IntConsumer;

/** A display through Android's hidden calls, as the shell user. Read and tried on Android 17. */
final class AndroidScreen implements AppScreen {
    private static final String LISTENER = "android.app.ITaskStackListener";
    private static final String CHANGE = "android.window.WindowContainerTransaction";
    private static final int EVERY_DISPLAY = -1;
    private static final int PHONE_DISPLAY = 0;
    private static final int TOP = 0;
    private static final int BOTTOM = 1;

    private final AndroidTasks tasks;
    /** Android takes the space back when this process ends. */
    private final IBinder owner = new Binder();

    AndroidScreen(AndroidTasks tasks) {
        this.tasks = tasks;
    }

    @Override
    public Front front(int displayId) {
        for (Object info : on(displayId)) {
            if (!(boolean) Hidden.field(info, "isVisible")) continue;
            String app = AndroidTasks.app(info);
            if (app == null) return AndroidTasks.isMirrorHome(info) ? Front.HOME : Front.LAUNCHER;
            int bars = shownBars(info);
            return new Front((int) Hidden.field(info, "taskId"), app, (bars & WindowInsets.Type.statusBars()) == 0,
                (bars & WindowInsets.Type.navigationBars()) == 0, (int) Hidden.field(info, "numActivities"));
        }
        return null;
    }

    @Override
    public void showHome(int displayId) {
        for (Object info : on(displayId)) {
            if (AndroidTasks.isMirrorHome(info)) tasks.bringToFront((int) Hidden.field(info, "taskId"));
        }
    }

    /** What the app wants to see of Android's bars. All of it before Android 16, which does not tell. */
    private static int shownBars(Object info) {
        try {
            return (int) Hidden.field(info, "requestedVisibleTypes");
        } catch (UnsupportedOperationException e) {
            return -1;
        }
    }

    @Override
    public List<Integer> tasks(int displayId) {
        List<Integer> found = new ArrayList<>();
        for (Object info : on(displayId)) found.add((int) Hidden.field(info, "taskId"));
        return found;
    }

    private List<Object> on(int displayId) {
        List<Object> found = new ArrayList<>();
        // Checked here too, see AndroidTasks.on().
        for (Object info : tasks.tasks(displayId)) if ((int) Hidden.field(info, "displayId") == displayId) found.add(info);
        return found;
    }

    /**
     * InsetsSource.FLAG_SUPPRESS_SCRIM. Android's own bar for gestures has it too. Without it Android takes the space
     * for one with three buttons, and paints a grey strip over the app there.
     */
    private static final int SUPPRESS_SCRIM = 1;

    @Override
    public void reserve(int task, int top, int bottom) {
        Object token = null;
        // The task may have left our display a moment ago.
        for (Object info : tasks.tasks(EVERY_DISPLAY)) if ((int) Hidden.field(info, "taskId") == task) token = Hidden.field(info, "token");
        if (token == null) return;
        Object change = Hidden.create(CHANGE);
        source(change, token, TOP, WindowInsets.Type.statusBars(), Insets.of(0, top, 0, 0), 0);
        source(change, token, BOTTOM, WindowInsets.Type.navigationBars(), Insets.of(0, 0, 0, bottom), SUPPRESS_SCRIM);
        tasks.apply(change);
    }

    private void source(Object change, Object token, int index, int type, Insets size, int flags) {
        Class<?> container = Hidden.type("android.window.WindowContainerToken");
        if (size.equals(Insets.NONE)) {
            Hidden.call(change, "removeInsetsSource", new Class<?>[] {container, IBinder.class, int.class, int.class}, token, owner, index, type);
            return;
        }
        // Belongs to the edge of the task, so it stays right when the display gets another size.
        Hidden.call(change, "addInsetsSource",
            new Class<?>[] {container, IBinder.class, int.class, int.class, Insets.class, Rect[].class, int.class},
            token, owner, index, type, size, null, flags);
    }

    @Override
    public boolean isHidden(int task) {
        tasks.takePicture(task);
        return !tasks.hasPicture(task);
    }

    @Override
    public boolean isOnPhone(int task) {
        for (Object info : on(PHONE_DISPLAY)) {
            if ((int) Hidden.field(info, "taskId") == task) return (boolean) Hidden.field(info, "isVisible");
        }
        return false;
    }

    @Override
    public void openOnPhone(int task) {
        tasks.openOnPhone(task);
    }

    @Override
    public void goBack(int displayId) {
        AndroidBack.go(tasks.activityTasks(), displayId);
    }

    @Override
    public Back startBack(int displayId, BackGesture first) {
        return AndroidBack.start(tasks.activityTasks(), displayId, first);
    }

    @Override
    public Runnable watchConfirm(Consumer<Boolean> asks) {
        return AndroidConfirm.watch(asks);
    }

    @Override
    public Runnable watch(Runnable changed, IntConsumer opened) {
        Object listener = AndroidEvents.listener(LISTENER, changed, Map.of("onActivityRestartAttempt", data -> {
            // Its first value is the task, after a number that is 0 without one.
            if (data.readInt() != 0) opened.accept(ActivityManager.RunningTaskInfo.CREATOR.createFromParcel(data).taskId);
        }));
        Class<?>[] types = {Hidden.type(LISTENER)};
        Hidden.call(tasks.activityTasks(), "registerTaskStackListener", types, listener);
        return () -> Hidden.call(tasks.activityTasks(), "unregisterTaskStackListener", types, listener);
    }
}
