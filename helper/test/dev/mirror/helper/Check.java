package dev.mirror.helper;

import java.util.Objects;

/** Assertions. */
final class Check {
    interface Body {
        void run() throws Exception;
    }

    private Check() {}

    static void isTrue(boolean value, String what) {
        if (!value) throw new AssertionError(what);
    }

    static void equal(Object expected, Object actual) {
        if (!Objects.deepEquals(expected, actual)) {
            throw new AssertionError("expected " + show(expected) + ", got " + show(actual));
        }
    }

    /** The error's text has to hold these words. */
    static void fails(String words, Body body) {
        try {
            body.run();
        } catch (Exception e) {
            isTrue(String.valueOf(e.getMessage()).contains(words), "the error says: " + e.getMessage());
            return;
        }
        throw new AssertionError("no error, expected one with: " + words);
    }

    private static String show(Object value) {
        return value instanceof byte[] ? java.util.Arrays.toString((byte[]) value) : String.valueOf(value);
    }
}
