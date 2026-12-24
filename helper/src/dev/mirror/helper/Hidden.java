package dev.mirror.helper;

import java.lang.reflect.InvocationTargetException;

/**
 * Calls into Android that the SDK does not show. A missing name throws UnsupportedOperationException. An
 * error inside the call throws IllegalStateException with Android's reason.
 */
final class Hidden {
    private static final Class<?>[] NOTHING = {};

    private Hidden() {}

    static Class<?> type(String name) {
        try {
            return Class.forName(name);
        } catch (ClassNotFoundException e) {
            throw missing(name);
        }
    }

    static Object create(String type) {
        try {
            return type(type).getConstructor().newInstance();
        } catch (NoSuchMethodException | InstantiationException | IllegalAccessException e) {
            throw missing(type + "()");
        } catch (InvocationTargetException e) {
            throw failed(type, e);
        }
    }

    static Object call(Object target, String method) {
        return call(target, method, NOTHING);
    }

    static Object call(Object target, String method, Class<?>[] types, Object... values) {
        return invoke(target.getClass(), target, method, types, values);
    }

    static Object callStatic(String type, String method) {
        return invoke(type(type), null, method, NOTHING);
    }

    static Object callStatic(String type, String method, Class<?>[] types, Object... values) {
        return invoke(type(type), null, method, types, values);
    }

    static Object field(Object target, String name) {
        try {
            return target.getClass().getField(name).get(target);
        } catch (NoSuchFieldException | IllegalAccessException e) {
            throw missing(target.getClass().getSimpleName() + "." + name);
        }
    }

    private static Object invoke(Class<?> type, Object target, String method, Class<?>[] types, Object... values) {
        try {
            java.lang.reflect.Method found = type.getMethod(method, types);
            // The class behind a service is private, its methods are not.
            found.setAccessible(true);
            return found.invoke(target, values);
        } catch (NoSuchMethodException | IllegalAccessException e) {
            throw missing(type.getSimpleName() + "." + method);
        } catch (InvocationTargetException e) {
            throw failed(method, e);
        }
    }

    private static UnsupportedOperationException missing(String what) {
        return new UnsupportedOperationException("This Android version has no " + what + ".");
    }

    private static IllegalStateException failed(String what, InvocationTargetException e) {
        Throwable cause = e.getCause();
        // An older service answers so for a call that only its client knows.
        if (cause instanceof NoSuchMethodError || cause instanceof AbstractMethodError) throw missing(what);
        return new IllegalStateException(what + " failed: " + cause, cause);
    }
}
