package dev.mirror.helper;

import java.util.ArrayList;
import java.util.List;
import java.util.function.Consumer;

/** A phone whose calls a test makes. */
final class FakeCallSound implements CallSound {
    final List<String> log = new ArrayList<>();
    State state = State.NONE;
    boolean refuses;
    Consumer<byte[]> heard;

    @Override public State state() { return state; }
    @Override public void silence() { log.add("silence"); }
    @Override public void acceptRinging() { log.add("accept"); }
    @Override public void endCall() { log.add("end"); }

    @Override
    public Voices open(Consumer<byte[]> heard) {
        if (refuses) throw new IllegalStateException("no sound");
        this.heard = heard;
        log.add("open");
        return new Voices() {
            @Override public void say(byte[] pcm) { log.add("say " + pcm.length); }
            @Override public void close() { log.add("close"); }
        };
    }
}
