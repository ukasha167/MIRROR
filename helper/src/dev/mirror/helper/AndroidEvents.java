package dev.mirror.helper;

import android.os.Binder;
import android.os.IBinder;
import android.os.Parcel;
import java.lang.reflect.Field;
import java.lang.reflect.Proxy;
import java.util.function.Consumer;

/**
 * A listener for one of Android's hidden interfaces that tells that something happened. Whoever listens reads
 * the state again. For one call the listener can get what Android says with it.
 */
final class AndroidEvents extends Binder {
    private final Runnable happened;
    private final String name;
    /** The number of the call that values wants, or 0. It differs between Android versions. */
    private final int wanted;
    private final Consumer<Parcel> values;

    private AndroidEvents(Runnable happened, String name, int wanted, Consumer<Parcel> values) {
        this.happened = happened;
        this.name = name;
        this.wanted = wanted;
        this.values = values;
    }

    /** An object of the interface with this name. Every call from Android to it runs happened. */
    static Object listener(String name, Runnable happened) {
        return stub(Hidden.type(name), new AndroidEvents(happened, name, 0, null));
    }

    /** The same. For this one method, values gets what comes with it first. */
    static Object listener(String name, Runnable happened, String method, Consumer<Parcel> values) {
        int number = 0;
        try {
            Field field = Class.forName(name + "$Stub").getDeclaredField("TRANSACTION_" + method);
            field.setAccessible(true);
            number = field.getInt(null);
        } catch (ReflectiveOperationException e) {
            Trace.log("No news from " + method, e);
        }
        return stub(Hidden.type(name), new AndroidEvents(happened, name, number, values));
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
        // Android gives this object to no app.
        if (code == wanted) {
            try {
                data.enforceInterface(name);
                values.accept(data);
            } catch (RuntimeException e) {
                Trace.log("An event of Android cannot be read", e);
            }
        }
        happened.run();
        if (reply != null) reply.writeNoException();
        return true;
    }
}
