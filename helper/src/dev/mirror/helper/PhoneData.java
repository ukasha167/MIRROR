package dev.mirror.helper;

import dev.mirror.link.LinkMessages.PhoneStatus;

/** The phone's battery, signals and clock. */
interface PhoneData {
    /** Not known, or no such connection. */
    int NONE = 255;

    /** Takes up to 200 ms. */
    PhoneStatus read();

    /** Calls changed on any thread when Android reports the battery. The result ends that. */
    Runnable watch(Runnable changed);
}
