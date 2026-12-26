package dev.mirror.helper;

import android.os.Binder;
import android.os.IBinder;
import android.os.Parcel;
import java.lang.reflect.Field;
import java.lang.reflect.Proxy;
import java.util.HashMap;
import java.util.Map;
import java.util.function.Consumer;

/**
 * A listener for one of Android's hidden interfaces that tells that something happened. Whoever listens reads
 * the state again. For some calls the listener can get what Android says with it.
 */
final class AndroidEvents extends Binder {
    private final Runnable happened;
    private final String name;
    /** By the number of the call, which differs between Android versions. */
    private final Map<Integer, Consumer<Parcel>> values;

    private AndroidEvents(Runnable happened, String name, Map<Integer, Consumer<Parcel>> values) {
        this.happened = happened;
        this.name = name;
        this.values = values;
    }

    /** An object of the interface with this name. Every call from Android to it runs happened. */
    static Object listener(String name, Runnable happened) {
        return stub(Hidden.type(name), new AndroidEvents(happened, name, Map.of()));
    }

    /** The same. For each of these methods, its consumer gets what comes with it first. */
    static Object listener(String name, Runnable happened, Map<String, Consumer<Parcel>> values) {
        Map<Integer, Consumer<Parcel>> numbered = new HashMap<>();
        values.forEach((method, value) -> {
            try {
                Field field = Class.forName(name + "$Stub").getDeclaredField("TRANSACTION_" + method);
                field.setAccessible(true);
                numbered.put(field.getInt(null), value);
            } catch (ReflectiveOperationException e) {
                Trace.log("No news from " + method, e);
            }
        });
        return stub(Hidden.type(name), new AndroidEvents(happened, name, numbered));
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
        Consumer<Parcel> value = values.get(code);
        if (value != null) {
            try {
                data.enforceInterface(name);
                value.accept(data);
            } catch (RuntimeException e) {
                Trace.log("An event of Android cannot be read", e);
            }
        }
        happened.run();
        if (reply != null) reply.writeNoException();
        return true;
    }
}
