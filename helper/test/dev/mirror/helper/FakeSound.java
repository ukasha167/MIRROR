package dev.mirror.helper;

import java.util.ArrayList;
import java.util.List;

/** A phone that is locked and touched when a test says so. */
final class FakeSound implements PhoneSound {
    /** "pause X" for an app, "pause all". */
    final List<String> calls = new ArrayList<>();
    boolean canSwitch = true;
    boolean locked;
    boolean plays = true;
    Runnable lockChanged;
    /** Null while nobody waits for a touch. */
    Runnable touched;

    @Override
    public boolean canSwitch() {
        return canSwitch;
    }

    @Override
    public boolean isLocked() {
        return locked;
    }

    @Override
    public Runnable watchLock(Runnable changed) {
        lockChanged = changed;
        return () -> lockChanged = null;
    }

    @Override
    public Runnable awaitTouch(Runnable onTouch) {
        touched = onTouch;
        return () -> {
            if (touched == onTouch) touched = null;
        };
    }

    @Override
    public boolean pause(String packageName) {
        calls.add("pause " + (packageName == null ? "all" : packageName));
        return plays;
    }

    @Override
    public void play(String packageName) {
        calls.add("play " + packageName);
    }

    @Override
    public int uid(String packageName) {
        if (packageName.endsWith("gone")) throw new IllegalStateException("no such app");
        return 10_000 + packageName.length();
    }
}
