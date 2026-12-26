package dev.mirror.helper;

import dev.mirror.link.LinkMessages.BackGesture;
import java.util.List;
import java.util.function.Consumer;
import java.util.function.IntConsumer;

/**
 * What a display shows, and what the helper changes about it. Every call may take some ms.
 *
 * Each call throws UnsupportedOperationException when this Android version lacks what it needs, and
 * another RuntimeException when Android refuses. As with AppTasks, whoever calls checks first that a task
 * is the session's own.
 */
interface AppScreen {
    /** The app in front, Front.HOME for Mirror Home, Front.LAUNCHER for Android's own. Null while nothing is visible. */
    Front front(int displayId);

    /** Brings Mirror Home to the front if this display has it. */
    void showHome(int displayId);

    /** Every task on this display, launchers too. */
    List<Integer> tasks(int displayId);

    /** Keeps this many pixels free at the top and the bottom of a task. 0 and 0 gives them back. */
    void reserve(int task, int top, int bottom);

    /** Takes a picture of a visible task. True when its app blocks that. */
    boolean isHidden(int task);

    /** True while the phone's own screen shows this task. Never while the phone is locked. */
    boolean isOnPhone(int task);

    /** Moves a task to the front of the phone's own screen, after what moves now. That may take a second. */
    void openOnPhone(int task);

    /** Back, without a key. */
    void goBack(int displayId);

    /** The app in front of this display may show what is behind it, until the swipe ends. */
    Back startBack(int displayId, BackGesture first);

    /** A swipe back that the app follows. After an end nothing happens any more. */
    interface Back {
        /** Android would show the screen before this one in the same app. */
        boolean showsPrevious();

        void move(BackGesture step);

        /** Goes back. */
        void commit();

        /** Everything is as before. */
        void cancel();
    }

    /**
     * Calls changed on any thread, often, after something about any app changed. Calls opened with a task that
     * was open already and that somebody opened again, on any display. The result ends both.
     */
    Runnable watch(Runnable changed, IntConsumer opened);

    /** Tells on any thread when an app begins to ask for a fingerprint, and when that is over. The result ends it. */
    Runnable watchConfirm(Consumer<Boolean> asks);

    final class Front {
        static final Front HOME = new Front(0, "", false, false);
        static final Front LAUNCHER = new Front(0, "", false, false);

        final int task;
        final String packageName;
        /** The app asks Android to hide its status bar. */
        final boolean hidesTop;
        /** The same for the navigation bar. */
        final boolean hidesBottom;
        /** How many of its screens are open, the one in front included. */
        final int screens;

        Front(int task, String packageName, boolean hidesTop, boolean hidesBottom) {
            this(task, packageName, hidesTop, hidesBottom, 1);
        }

        Front(int task, String packageName, boolean hidesTop, boolean hidesBottom, int screens) {
            this.screens = screens;
            this.task = task;
            this.packageName = packageName;
            this.hidesTop = hidesTop;
            this.hidesBottom = hidesBottom;
        }
    }
}
