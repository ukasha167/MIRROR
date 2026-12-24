package dev.mirror.helper;

import java.io.IOException;
import java.nio.ByteBuffer;

/** Taps and drags for the checks on a real phone. It looks at the app in front before each one. */
final class Touches {
    /** Throws when the app of the check is not in front. */
    interface Look {
        void check() throws Exception;
    }

    /** Takes one scrcpy control message. */
    interface Sink {
        void send(byte[] message) throws IOException;
    }

    private static final int STEPS = 20;
    private static final int DOWN = 0;
    private static final int UP = 1;
    private static final int MOVE = 2;

    private final int width;
    private final int height;
    private final Sink sink;
    private final Look look;
    private final long stepMs;

    Touches(int width, int height, long stepMs, Sink sink, Look look) {
        this.width = width;
        this.height = height;
        this.stepMs = stepMs;
        this.sink = sink;
        this.look = look;
    }

    /** A tap at a place given in percent of the width and height. */
    void tap(int x, int y) throws Exception {
        look.check();
        sink.send(touch(DOWN, x, y, 0xffff));
        sink.send(touch(UP, x, y, 0));
    }

    /** Drags on a thread of their own. */
    static final class Scroll {
        private final Thread thread;
        private volatile Exception failure;

        private Scroll(Touches touches, long ms) {
            thread = Threads.start("scroll", () -> {
                try {
                    touches.drag(ms);
                } catch (Exception e) {
                    failure = e;
                    // At once: a measurement may run on for 30 s before finish().
                    System.err.println("The scrolling stopped: " + e.getMessage());
                }
            });
        }

        /** Waits for the end. Throws what stopped the drags early. */
        void finish() throws Exception {
            thread.join();
            if (failure != null) throw failure;
        }
    }

    /** Drags down and up until the time is over. */
    Scroll scroll(long ms) {
        return new Scroll(this, ms);
    }

    private void drag(long ms) throws Exception {
        long end = System.nanoTime() + ms * 1_000_000;
        for (int i = 0; System.nanoTime() < end; i++) {
            boolean up = i / 4 % 2 == 0;
            look.check();
            sink.send(touch(DOWN, 50, up ? 80 : 25, 0xffff));
            for (int step = 1; step <= STEPS; step++) {
                Thread.sleep(stepMs);
                int moved = 55 * step / STEPS;
                sink.send(touch(MOVE, 50, up ? 80 - moved : 25 + moved, 0xffff));
            }
            sink.send(touch(UP, 50, up ? 25 : 80, 0));
        }
    }

    /** scrcpy's message 2: action, pointer id, x, y, width, height, pressure, two button masks. Big-endian, 32 bytes. */
    private byte[] touch(int action, int x, int y, int pressure) {
        return ByteBuffer.allocate(32).put((byte) 2).put((byte) action).putLong(-2)
            .putInt(width * x / 100).putInt(height * y / 100).putShort((short) width).putShort((short) height)
            .putShort((short) pressure).putInt(0).putInt(0).array();
    }
}
