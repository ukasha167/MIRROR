package dev.mirror.helper;

import android.os.Binder;
import java.lang.reflect.InvocationTargetException;
import java.lang.reflect.Proxy;

/**
 * Back as Android's own gesture does it, without a key or a touch: both are dropped on a screen that Android
 * hides on our display. Tried on Android 17 (spike S11).
 */
final class AndroidBack {
    private static final String RUNNER = "android.window.IBackAnimationRunner";
    private static final String ADAPTER = "android.window.BackAnimationAdapter";
    private static final String CALLBACK = "android.os.RemoteCallback";

    private AndroidBack() {}

    static void go(Object activityTasks, int displayId) {
        // Android asks the focused window, whatever display it is on.
        Hidden.call(activityTasks, "focusTopTask", new Class<?>[] {int.class}, displayId);
        Class<?>[] types = {Hidden.type(CALLBACK), Hidden.type(ADAPTER)};
        Object info = Hidden.call(activityTasks, "startBackNavigation", types, gone(), adapter(displayId));
        if (info == null) throw new IllegalStateException("Android found nothing to go back from.");
        Object callback = Hidden.call(info, "getOnBackInvokedCallback");
        if (callback != null) Hidden.call(callback, "onBackInvoked");
        // Also without a callback: Android would wait for the end of this one before it starts another.
        Hidden.call(info, "onBackNavigationFinished", new Class<?>[] {boolean.class}, callback != null);
        if (callback == null) throw new IllegalStateException("The app takes no Back.");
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

    /** Android calls it when the app goes away in the middle. */
    private static Object gone() {
        Class<?> listener = Hidden.type(CALLBACK + "$OnResultListener");
        Object nothing = Proxy.newProxyInstance(AndroidBack.class.getClassLoader(), new Class<?>[] {listener}, (self, method, values) -> null);
        try {
            return Hidden.type(CALLBACK).getConstructor(listener).newInstance(nothing);
        } catch (ReflectiveOperationException e) {
            throw new UnsupportedOperationException("This Android version has another " + CALLBACK + ".");
        }
    }
}
