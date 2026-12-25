package dev.mirror.helper;

import dev.mirror.link.LinkMessages.PhoneStatus;
import dev.mirror.link.LinkMessages.PhoneStyle;
import dev.mirror.link.LinkMessages.PhoneWallpaper;

/** The phone's battery, signals, clock and wallpaper. */
interface PhoneData {
    /** Not known, or no such connection. */
    int NONE = 255;

    /** Takes up to 200 ms. */
    PhoneStatus read();

    /** How the phone's own bars and back arrow look. Slow after a change only. */
    PhoneStyle style();

    /** The wallpaper, unless it is the one with the number known. Takes up to 300 ms. */
    PhoneWallpaper wallpaper(long known);

    /** Calls changed on any thread when Android reports the battery. The result ends that. */
    Runnable watch(Runnable changed);
}
