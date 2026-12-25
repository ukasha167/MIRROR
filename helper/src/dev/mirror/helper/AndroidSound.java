package dev.mirror.helper;

import android.content.ComponentName;
import android.media.session.PlaybackState;
import android.os.Build;
import android.system.ErrnoException;
import java.io.IOException;
import java.util.List;

/** Media sessions, the lock screen and the touch screen, as the shell user without a Context. Tried on Android 17. */
final class AndroidSound implements PhoneSound {
    private static final String WINDOWS = "android.view.IWindowManager";
    private static final String LOCK = "com.android.internal.policy.IKeyguardLockedStateListener";
    private static final String SESSIONS = "android.media.session.ISessionManager";
    private static final String SHELL = "com.android.shell";
    private static final int OWNER = 0;
    /** Sound that comes out here, and not on a TV or a speaker in the network. */
    private static final int LOCAL = 1;
    private static final long PAUSE_MS = 200;

    private final SystemCommand command;
    private List<String> touchScreens;

    AndroidSound(SystemCommand command) {
        this.command = command;
    }

    @Override
    public boolean canSwitch() {
        return Build.VERSION.SDK_INT >= 35;
    }

    @Override
    public boolean isLocked() {
        return (boolean) Hidden.call(AndroidService.find("window", WINDOWS), "isKeyguardLocked");
    }

    @Override
    public Runnable watchLock(Runnable changed) {
        Object windows = AndroidService.find("window", WINDOWS);
        Object listener = AndroidEvents.listener(LOCK, changed);
        Class<?>[] types = {Hidden.type(LOCK)};
        Hidden.call(windows, "addKeyguardLockedStateListener", types, listener);
        return () -> Hidden.call(windows, "removeKeyguardLockedStateListener", types, listener);
    }

    @Override
    public synchronized Runnable awaitTouch(Runnable touched) {
        try {
            if (touchScreens == null) touchScreens = TouchScreens.parse(command.run("/system/bin/getevent", "-p"));
            if (touchScreens.isEmpty()) throw new UnsupportedOperationException("This phone names no touch screen.");
            return TouchWait.start(touchScreens, touched);
        } catch (IOException | ErrnoException e) {
            throw new IllegalStateException("The touch screen cannot be watched: " + e.getMessage(), e);
        }
    }

    @Override
    public boolean pause(String packageName) {
        boolean isPaused = tell(packageName, true, "pause");
        if (isPaused) android.os.SystemClock.sleep(PAUSE_MS);
        return isPaused;
    }

    @Override
    public void play(String packageName) {
        tell(packageName, false, "play");
    }

    /** Sends a command to the players of an app, or of all when it is null, that play now or do not. True if there was one. */
    private static boolean tell(String packageName, boolean plays, String command) {
        boolean isTold = false;
        for (Object token : sessions()) {
            try {
                Object session = Hidden.call(token, "getBinder");
                if (packageName != null && !packageName.equals(Hidden.call(session, "getPackageName"))) continue;
                PlaybackState state = (PlaybackState) Hidden.call(session, "getPlaybackState");
                if (state == null || state.isActive() != plays) continue;
                Object output = Hidden.call(session, "getVolumeAttributes");
                if (output != null && (int) Hidden.call(output, "getPlaybackType") != LOCAL) continue;
                Hidden.call(session, command, new Class<?>[] {String.class}, SHELL);
                isTold = true;
            } catch (IllegalStateException e) {
                // It ended a moment ago. The others still have to hear it.
                Trace.log("A player does not " + command, e);
            }
        }
        return isTold;
    }

    private static List<?> sessions() {
        Object manager = AndroidService.find("media_session", SESSIONS);
        try {
            // The last value would leave only the sessions of one app.
            return (List<?>) Hidden.call(manager, "getSessions", new Class<?>[] {ComponentName.class, int.class, String.class}, null, OWNER, null);
        } catch (UnsupportedOperationException e) {
            return (List<?>) Hidden.call(manager, "getSessions", new Class<?>[] {ComponentName.class, int.class}, null, OWNER);
        }
    }

    @Override
    public int uid(String packageName) {
        int uid = (int) Hidden.call(AndroidService.find("package", "android.content.pm.IPackageManager"), "getPackageUid",
            new Class<?>[] {String.class, long.class, int.class}, packageName, 0L, OWNER);
        if (uid < 0) throw new IllegalStateException("Android knows no user for this app.");
        return uid;
    }
}
