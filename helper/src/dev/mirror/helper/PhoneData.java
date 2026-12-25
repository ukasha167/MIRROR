package dev.mirror.helper;

import dev.mirror.link.LinkMessages.PhoneStatus;
import dev.mirror.link.LinkMessages.PhoneStyle;

/** The phone's battery, signals and clock. */
interface PhoneData {
    /** Not known, or no such connection. */
    int NONE = 255;

    /** Takes up to 200 ms. */
    PhoneStatus read();

    /** How the phone's own bars and back arrow look. Slow after a change only. */
    PhoneStyle style();

    /** Calls changed on any thread when Android reports the battery. The result ends that. */
    Runnable watch(Runnable changed);
}
