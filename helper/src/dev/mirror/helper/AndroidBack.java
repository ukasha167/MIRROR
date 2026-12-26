package dev.mirror.helper;

import android.os.Binder;
import android.os.SystemClock;
import dev.mirror.link.LinkMessages.BackGesture;
import dev.mirror.link.LinkMessages.TouchpadAction;
import java.lang.reflect.Constructor;
import java.lang.reflect.InvocationTargetException;
import java.lang.reflect.Proxy;

/**
 * Back as Android's own gesture does it, without a key or a touch: both are dropped on a screen that Android
 * hides on our display. Tried on Android 17 (spike S11).
 *
 * An app that animates its way back hears of each step and shows its previous screen. Between the screens of an app
 * that does not, Android's own shell would draw the animation, and it cancels one that it did not start itself.
 */
final class AndroidBack implements AppScreen.Back {
    private static final String RUNNER = "android.window.IBackAnimationRunner";
    private static final String ADAPTER = "android.window.BackAnimationAdapter";
    private static final String CALLBACK = "android.os.RemoteCallback";
    private static final String EVENT = "android.window.BackMotionEvent";
    /** BackEvent.EDGE_LEFT and EDGE_RIGHT. */
    private static final int LEFT = 0, RIGHT = 1;

    /** BackNavigationInfo.TYPE_CROSS_ACTIVITY. */
    private static final int CROSS_ACTIVITY = 2;

    private Object info;
    /** The app's side. */
    private Object callback;
    private boolean isOver;

    private AndroidBack() {}

    /** All at once. */
    static void go(Object activityTasks, int displayId) {
        AndroidBack back = open(activityTasks, displayId);
        try {
            // An app that animates its way back ignores the end of a swipe that never began.
            back.begin(event(new BackGesture(TouchpadAction.BEGIN, true, 0, 0, 0, true)));
        } catch (UnsupportedOperationException e) {
            Trace.log("Back without a beginning", e);
        }
        back.commit();
    }

    static AndroidBack start(Object activityTasks, int displayId, BackGesture first) {
        // Before anything begins: this Android version may have another one.
        Object event = event(first);
        AndroidBack back = open(activityTasks, displayId);
        try {
            back.begin(event);
        } catch (RuntimeException e) {
            // Otherwise Android starts no other one, not even on the phone's own screen.
            back.finish(false);
            throw e;
        }
        return back;
    }

    private static AndroidBack open(Object activityTasks, int displayId) {
        // Android asks the focused window, whatever display it is on.
        Hidden.call(activityTasks, "focusTopTask", new Class<?>[] {int.class}, displayId);
        Class<?>[] types = {Hidden.type(CALLBACK), Hidden.type(ADAPTER)};
        AndroidBack back = new AndroidBack();
        synchronized (back) {
            back.info = Hidden.call(activityTasks, "startBackNavigation", types, gone(back::cancel), adapter(displayId));
            if (back.info == null) throw new IllegalStateException("Android found nothing to go back from.");
            back.callback = Hidden.call(back.info, "getOnBackInvokedCallback");
            if (back.callback != null) return back;
            back.finish(false);
            throw new IllegalStateException("The app takes no Back.");
        }
    }

    @Override
    public boolean showsPrevious() {
        return (int) Hidden.call(info, "getType") == CROSS_ACTIVITY;
    }

    @Override
    public synchronized void move(BackGesture step) {
        if (!isOver) progress(event(step));
    }

    @Override
    public synchronized void commit() {
        if (isOver) return;
        try {
            Hidden.call(callback, "onBackInvoked");
        } finally {
            finish(true);
        }
    }

    @Override
    public synchronized void cancel() {
        if (isOver) return;
        try {
            Hidden.call(callback, "onBackCancelled");
        } finally {
            finish(false);
        }
    }

    /** Also when nothing went back: Android would wait for the end of this one before it starts another. */
    private void finish(boolean wentBack) {
        isOver = true;
        Hidden.call(info, "onBackNavigationFinished", new Class<?>[] {boolean.class}, wentBack);
    }

    private void progress(Object event) {
        Hidden.call(callback, "onBackProgressed", new Class<?>[] {event.getClass()}, event);
    }

    private void begin(Object event) {
        try {
            // Since Android 17 QPR2. False: the app sees no touches of ours to follow, so the steps come from here.
            Hidden.call(callback, "onBackStarted", new Class<?>[] {event.getClass(), boolean.class}, event, false);
        } catch (UnsupportedOperationException e) {
            Hidden.call(callback, "onBackStarted", new Class<?>[] {event.getClass()}, event);
        }
    }

    /**
     * Its values differ between Android versions, but not their order: x, y and the progress are the first floats.
     * Speeds and an animated window, which only some versions want, stay empty.
     */
    private static Object event(BackGesture step) {
        float[] floats = {step.x, step.y, step.progress / 65535f, 0, 0};
        for (Constructor<?> each : Hidden.type(EVENT).getConstructors()) {
            Class<?>[] types = each.getParameterTypes();
            Object[] values = new Object[types.length];
            int used = 0;
            for (int i = 0; i < types.length; i++) {
                if (types[i] == float.class) values[i] = used < floats.length ? floats[used] : 0f;
                if (types[i] == float.class) used++;
                else if (types[i] == long.class) values[i] = SystemClock.uptimeMillis();
                else if (types[i] == boolean.class) values[i] = step.goesBack;
                else if (types[i] == int.class) values[i] = step.fromLeft ? LEFT : RIGHT;
            }
            // Three floats since Android 16, five before.
            if (used != 3 && used != 5) continue;
            try {
                return each.newInstance(values);
            } catch (ReflectiveOperationException | IllegalArgumentException e) {
                Trace.log("Another " + EVENT, e);
            }
        }
        throw new UnsupportedOperationException("This Android version has another " + EVENT + ".");
    }

    /** Without an animation of ours. */
    private static Object adapter(int displayId) {
        Class<?> runner = Hidden.type(RUNNER);
        try {
            Class<?> type = Hidden.type(ADAPTER);
            Object adapter = type.getConstructor(runner).newInstance(AndroidEvents.stub(runner, new Binder()));
            java.lang.reflect.Field animators = type.getDeclaredField("mSupportedAnimators");
            animators.setAccessible(true);
            // Null would make Android fail.
            animators.set(adapter, new int[0]);
            type.getField("mOriginDisplayId").set(adapter, displayId);
            return adapter;
        } catch (NoSuchMethodException | NoSuchFieldException | InstantiationException | IllegalAccessException e) {
            throw new UnsupportedOperationException("This Android version has another " + ADAPTER + ".");
        } catch (InvocationTargetException e) {
            throw new IllegalStateException(ADAPTER + " failed: " + e.getCause(), e.getCause());
        }
    }

    /** Android calls it when the app goes away in the middle, with nothing. Other news comes with something. */
    private static Object gone(Runnable cancel) {
        Class<?> listener = Hidden.type(CALLBACK + "$OnResultListener");
        Object told = Proxy.newProxyInstance(AndroidBack.class.getClassLoader(), new Class<?>[] {listener}, (self, method, values) -> {
            if (method.getName().equals("onResult") && values[0] == null) SessionScreen.guarded("A swipe back stays", cancel::run);
            return null;
        });
        try {
            return Hidden.type(CALLBACK).getConstructor(listener).newInstance(told);
        } catch (ReflectiveOperationException e) {
            throw new UnsupportedOperationException("This Android version has another " + CALLBACK + ".");
        }
    }
}
