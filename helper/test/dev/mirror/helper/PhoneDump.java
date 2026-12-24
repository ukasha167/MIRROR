package dev.mirror.helper;

/**
 * Reads the output of "dumpsys activity activities" for the checks on a real phone (test/phone).
 *
 * <pre>
 * Display #57 (activities from top to bottom):
 *   * Task{fa6983c #3318 type=standard A=10220:com.example U=0 visible=true sz=1}
 *     topResumedActivity=ActivityRecord{3858692 u0 com.example/.Main t3318}
 *     * Hist  #0: ActivityRecord{3858692 u0 com.example/.Main t3318}
 * </pre>
 */
final class PhoneDump {
    private PhoneDump() {}

    /** The lines of one display, without its first. Empty when there is no such display. */
    private static String display(long id, String dump) {
        for (String block : dump.split("(?m)^Display #")) {
            if (block.startsWith(id + " ")) return block.substring(block.indexOf('\n') + 1);
        }
        return "";
    }

    /** The activity in front, such as "com.example/.Main", or null. */
    static String front(long display, String dump) {
        for (String line : display(display, dump).split("\n")) {
            if (!line.contains("topResumedActivity=")) continue;
            for (String word : line.split(" ")) if (word.contains("/")) return word;
            return null;
        }
        return null;
    }

    static boolean isInFront(String app, long display, String dump) {
        String front = front(display, dump);
        return front != null && front.startsWith(app + "/");
    }
}
