package dev.mirror.helper;

import dev.mirror.link.LinkMessages.PhoneStatus;
import dev.mirror.link.LinkMessages.PhoneStyle;
import dev.mirror.link.LinkMessages.PhoneWallpaper;

/** A phone's battery and clock. */
final class FakeData implements PhoneData {
    PhoneStatus status = new PhoneStatus(80, false, 4, NONE, true, "Europe/Berlin");
    PhoneStyle style = new PhoneStyle(115, true, 0xffe2e2e2L, 0xff474747L);
    long wallpaper = 7;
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
    public PhoneWallpaper wallpaper(long known) {
        return known == wallpaper ? new PhoneWallpaper(known, false, new byte[0]) : new PhoneWallpaper(wallpaper, true, new byte[] {1, 2, 3});
    }

    @Override
    public Runnable watch(Runnable onChange) {
        changed = onChange;
        return () -> changed = null;
    }
}
