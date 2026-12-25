package dev.mirror.helper;

import dev.mirror.link.LinkMessages.PhoneStatus;
import dev.mirror.link.LinkMessages.PhoneStyle;

/** A phone's battery and clock. */
final class FakeData implements PhoneData {
    PhoneStatus status = new PhoneStatus(80, false, 4, NONE, true, "Europe/Berlin");
    PhoneStyle style = new PhoneStyle(115, true, 0xffe2e2e2L, 0xff474747L);
    int reads;
    Runnable changed;

    @Override
    public PhoneStatus read() {
        reads++;
        return status;
    }

    @Override
    public PhoneStyle style() {
        return style;
    }

    @Override
    public Runnable watch(Runnable onChange) {
        changed = onChange;
        return () -> changed = null;
    }
}
