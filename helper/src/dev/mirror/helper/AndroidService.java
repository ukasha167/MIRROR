package dev.mirror.helper;

import android.os.IBinder;

/** Finds Android's services without a Context. */
final class AndroidService {
    private AndroidService() {}

    /** The service with this name, as the interface it has. */
    static Object find(String name, String type) {
        IBinder binder = (IBinder) Hidden.callStatic("android.os.ServiceManager", "getService", new Class<?>[] {String.class}, name);
        if (binder == null) throw new UnsupportedOperationException("This phone has no service " + name + ".");
        return Hidden.callStatic(type + "$Stub", "asInterface", new Class<?>[] {IBinder.class}, binder);
    }
}
