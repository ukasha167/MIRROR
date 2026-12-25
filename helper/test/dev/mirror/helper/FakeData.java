package dev.mirror.helper;

import dev.mirror.link.LinkMessages.PhoneStatus;

/** A phone's battery and clock. */
final class FakeData implements PhoneData {
    PhoneStatus status = new PhoneStatus(80, false, 4, NONE, true, "Europe/Berlin");
    int reads;
    Runnable changed;

    @Override
    public PhoneStatus read() {
        reads++;
        return status;
    }

    @Override
    public Runnable watch(Runnable onChange) {
        changed = onChange;
        return () -> changed = null;
    }
}
