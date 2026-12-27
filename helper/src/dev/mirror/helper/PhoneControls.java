package dev.mirror.helper;

import dev.mirror.link.LinkMessages.QuickControl;
import dev.mirror.link.LinkMessages.QuickSettingsState;

/**
 * Reads and changes the phone's quick settings: Wi-Fi, Bluetooth, Do Not Disturb, flashlight,
 * brightness and media volume.
 */
interface PhoneControls {
    int OFF = 0;
    int ON = 1;
    /** Not known, or this phone has no such control. */
    int UNKNOWN = 255;

    QuickSettingsState read();

    /** Value is 0/1 for toggles and 0..100 for brightness and volume. */
    void set(QuickControl control, int value);

    /** A phone with no quick settings, for tests that do not check them. */
    static PhoneControls none() {
        QuickSettingsState empty = new QuickSettingsState(UNKNOWN, UNKNOWN, UNKNOWN, UNKNOWN, UNKNOWN, UNKNOWN);
        return new PhoneControls() {
            @Override public QuickSettingsState read() { return empty; }
            @Override public void set(QuickControl control, int value) {}
        };
    }
}
