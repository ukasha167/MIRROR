package dev.mirror.helper;

import java.util.function.Consumer;

/** The helper's log. The daemon sends it to logcat. Never log addresses, keys or message contents. */
final class Trace {
    private static volatile Consumer<String> sink = line -> {};

    private Trace() {}

    static void to(Consumer<String> newSink) {
        sink = newSink;
    }

    static void log(String line) {
        sink.accept(line);
    }

    static void log(String line, Throwable cause) {
        sink.accept(line + ": " + cause);
    }
}
