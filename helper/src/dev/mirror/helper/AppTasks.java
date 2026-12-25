package dev.mirror.helper;

import java.util.List;

/**
 * Android's tasks: the apps open on a display. Every call may take some ms, and the first one more.
 *
 * Each call throws UnsupportedOperationException when this Android version lacks what it needs, and
 * another RuntimeException when Android refuses. Whoever calls checks first that the task is on the
 * session's own display or on the phone's screen, because Android itself does not.
 */
interface AppTasks {
    /** The apps on this display, front first, without launchers and other parts of the system. */
    List<App> on(int displayId);

    /** The apps used on the phone's own screen, the last one first. Some of them may have ended since. */
    List<App> onPhone();

    /** The app's name for the user, or its package name when Android has none. */
    String label(String packageName);

    /** The app's icon as PNG. Empty when there is none, or when it is too large. */
    byte[] icon(String packageName);

    /** Android keeps a new picture of a visible task in place of the last one. */
    void takePicture(int task);

    /** False without a picture, and for an app that blocks screenshots. */
    boolean hasPicture(int task);

    /** The picture that Android keeps, or null in the cases where hasPicture is false. */
    SmallPicture picture(int task);

    void bringToFront(int task);

    /** Moves a task from the phone's own screen to the front of this display. */
    void bringHere(int task, int displayId);

    void end(int task);

    /** Moves a task from this display to the phone's own one, behind everything there. It keeps running. */
    void sendToPhone(int task, int displayId);

    final class App {
        final int task;
        final String packageName;
        final boolean visible;
        /** When it was used last. Only good for comparing. */
        final long used;

        App(int task, String packageName, boolean visible, long used) {
            this.task = task;
            this.packageName = packageName;
            this.visible = visible;
            this.used = used;
        }
    }
}
