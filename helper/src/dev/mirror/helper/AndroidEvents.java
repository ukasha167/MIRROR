package dev.mirror.helper;

import android.os.Binder;
import android.os.IBinder;
import android.os.Parcel;
import java.lang.reflect.Proxy;

/**
 * A listener for one of Android's hidden interfaces that only tells that something happened. The numbers of
 * the calls differ between Android versions, so it does not look at them: whoever listens reads the state again.
 */
final class AndroidEvents extends Binder {
    private final Runnable happened;

    private AndroidEvents(Runnable happened) {
        this.happened = happened;
    }

    /** An object of the interface with this name. Every call from Android to it runs happened. */
    static Object listener(String name, Runnable happened) {
        return stub(Hidden.type(name), new AndroidEvents(happened));
    }

    /** An object of the interface that is only good for sending its binder to Android. */
    static Object stub(Class<?> type, IBinder binder) {
        return Proxy.newProxyInstance(AndroidEvents.class.getClassLoader(), new Class<?>[] {type}, (self, method, values) -> {
            switch (method.getName()) {
                case "asBinder": return binder;
                case "hashCode": return System.identityHashCode(self);
                case "equals": return self == values[0];
                case "toString": return type.getSimpleName();
                default: return null;
            }
        });
    }

    @Override
    protected boolean onTransact(int code, Parcel data, Parcel reply, int flags) throws android.os.RemoteException {
        if (code < FIRST_CALL_TRANSACTION || code > LAST_CALL_TRANSACTION) return super.onTransact(code, data, reply, flags);
        // Any app that got hold of this could call too. It could make the helper look again, and no more.
        happened.run();
        if (reply != null) reply.writeNoException();
        return true;
    }
}
