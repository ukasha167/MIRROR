package dev.mirror.helper;

/** The process behind one session: a virtual display, its encoder and its sound. */
interface Child {
    /** Queues one scrcpy control message. Never blocks. */
    void send(byte[] controlMessage);

    /** Ends the process and its display. Never blocks. Safe to call twice. */
    void stop();

    interface Starter {
        /** Returns at once. The listener hears how it went later, on another thread. */
        Child start(SessionRequest request, ChildListener listener);
    }
}
