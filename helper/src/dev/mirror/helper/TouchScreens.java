package dev.mirror.helper;

import java.util.ArrayList;
import java.util.List;

/** Finds the phone's touch screens. */
final class TouchScreens {
    private static final String DEVICE = "add device ";
    /** ABS_MT_POSITION_X, what a finger on a surface sends. */
    private static final String FINGER = "0035";
    /** The surface is a screen and not a touchpad. */
    private static final String ON_SCREEN = "INPUT_PROP_DIRECT";

    private TouchScreens() {}

    /**
     * The paths of the touch screens in the output of "getevent -p", which has a block for each device:
     *
     * <pre>
     * add device 2: /dev/input/event4
     *   name:     "touch"
     *   events:
     *     ABS (0003): 0035  : value 0, min 0, max 1439, fuzz 0, flat 0, resolution 0
     *   input props:
     *     INPUT_PROP_DIRECT
     * </pre>
     */
    static List<String> parse(String text) {
        List<String> found = new ArrayList<>();
        for (String block : text.split(DEVICE)) {
            int colon = block.indexOf(": ");
            int end = block.indexOf('\n');
            if (colon < 0 || end < colon || !block.contains(ON_SCREEN) || !block.contains(FINGER + "  : value")) continue;
            String path = block.substring(colon + 2, end).trim();
            if (path.matches("/dev/input/event\\d+")) found.add(path);
        }
        return found;
    }
}
