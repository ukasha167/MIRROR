package dev.mirror.helper;

import android.content.AttributionSource;
import android.os.Binder;
import android.os.Bundle;
import android.os.IBinder;

/** Exchanges binders with a part of the Android app, through one of its providers. */
final class AppBridge {
    private static final int OWNER = 0;
    private static final String SHELL = "com.android.shell";

    private AppBridge() {}

    /** Starts the app if it does not run. Throws UnsupportedOperationException when it has no such part. */
    static IBinder connect(String authority, String method, String name, IBinder own) {
        return connect(authority, method, name, own, new Bundle());
    }

    /** `values` go to the app beside our binder. */
    static IBinder connect(String authority, String method, String name, IBinder own, Bundle values) {
        Object manager = AndroidService.find("activity", "android.app.IActivityManager");
        IBinder token = new Binder();
        Object holder = Hidden.call(manager, "getContentProviderExternal",
            new Class<?>[] {String.class, int.class, IBinder.class, String.class}, authority, OWNER, token, null);
        if (holder == null) throw new UnsupportedOperationException("The phone has no " + authority + ".");
        try {
            Bundle ours = new Bundle(values);
            ours.putBinder(name, own);
            AttributionSource shell = new AttributionSource.Builder(android.os.Process.myUid()).setPackageName(SHELL).build();
            Bundle theirs = (Bundle) Hidden.call(Hidden.field(holder, "provider"), "call",
                new Class<?>[] {AttributionSource.class, String.class, String.class, String.class, Bundle.class},
                shell, authority, method, null, ours);
            IBinder app = theirs == null ? null : theirs.getBinder(name);
            if (app == null) throw new UnsupportedOperationException("Mirror's app gave no answer for " + authority + ".");
            return app;
        } finally {
            Hidden.call(manager, "removeContentProviderExternal", new Class<?>[] {String.class, IBinder.class}, authority, token);
        }
    }
}
