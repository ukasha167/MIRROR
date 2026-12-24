package dev.mirror.helper;

/** Makes the helper's threads. */
final class Threads {
    /** The default is 1 MiB. A TLS handshake with certificates needs the most, and fits in this. */
    private static final long STACK_BYTES = 256 * 1024;

    private Threads() {}

    static Thread create(String name, Runnable body) {
        Thread thread = new Thread(null, body, name, STACK_BYTES);
        thread.setDaemon(true);
        return thread;
    }

    static Thread start(String name, Runnable body) {
        Thread thread = create(name, body);
        thread.start();
        return thread;
    }
}
