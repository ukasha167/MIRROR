package dev.mirror.helper;

import java.util.ArrayList;
import java.util.List;

/** A child whose events the test sends. */
final class FakeChild implements Child {
    /** Remembers every child it starts. */
    static final class Starter implements Child.Starter {
        final List<FakeChild> children = new ArrayList<>();

        @Override
        public synchronized Child start(SessionRequest request, ChildListener listener) {
            FakeChild child = new FakeChild(listener);
            children.add(child);
            return child;
        }

        synchronized FakeChild last() {
            return children.get(children.size() - 1);
        }
    }

    final ChildListener events;
    private final List<byte[]> sent = new ArrayList<>();
    volatile boolean stopped;

    private FakeChild(ChildListener events) {
        this.events = events;
    }

    @Override
    public synchronized void send(byte[] controlMessage) {
        sent.add(controlMessage);
    }

    @Override
    public void stop() {
        stopped = true;
    }

    synchronized int count(int type) {
        int count = 0;
        for (byte[] message : sent) if (message[0] == type) count++;
        return count;
    }

    /** The last message of this type, or null. */
    synchronized byte[] last(int type) {
        byte[] last = null;
        for (byte[] message : sent) if (message[0] == type) last = message;
        return last;
    }

    int keyFrameRequests() {
        return count(125);
    }

    int beats() {
        return count(127);
    }

    /** What the child had to stop, in order: 1 the picture, 2 the sound, 3 both, 0 nothing. */
    synchronized String pauses() {
        StringBuilder all = new StringBuilder();
        for (byte[] message : sent) if (message[0] == 126) all.append(message[1]);
        return all.toString();
    }

    /** The last bit rate it was told, or 0. */
    synchronized int bitRate() {
        int last = 0;
        for (byte[] message : sent) if (message[0] == 124) last = java.nio.ByteBuffer.wrap(message).getInt(1);
        return last;
    }

    /** The first events of a real child. */
    void open(int displayId) {
        events.displayOpened(displayId);
        events.videoSize(1080, 2340);
        events.videoConfig(new byte[] {1, 2, 3});
        events.videoFrame(1, true, new byte[] {10});
    }
}
