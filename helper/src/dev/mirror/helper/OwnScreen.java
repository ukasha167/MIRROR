package dev.mirror.helper;

import dev.mirror.link.LinkMessages.PhoneScreen;

/** Reads the size of the phone's own screen. The SDK gives it only to a program with a Context. */
final class OwnScreen {
    private OwnScreen() {}

    /** The screen as it is now: a foldable has two. Null when this Android version does not tell. */
    static PhoneScreen read() {
        try {
            Object displays = Hidden.callStatic("android.hardware.display.DisplayManagerGlobal", "getInstance");
            Object info = Hidden.call(displays, "getDisplayInfo", new Class<?>[] {int.class}, 0);
            if (info == null) return null;
            return upright((Integer) Hidden.field(info, "logicalWidth"), (Integer) Hidden.field(info, "logicalHeight"),
                (Integer) Hidden.field(info, "rotation"), (Integer) Hidden.field(info, "logicalDensityDpi"));
        } catch (RuntimeException e) {
            Trace.log("No size of the phone's screen", e);
            return null;
        }
    }

    /** Android gives the size as the phone is held. A rotation of 1 or 3 is a quarter turn. */
    static PhoneScreen upright(int width, int height, int rotation, int dpi) {
        return rotation % 2 == 0 ? new PhoneScreen(width, height, dpi) : new PhoneScreen(height, width, dpi);
    }
}
