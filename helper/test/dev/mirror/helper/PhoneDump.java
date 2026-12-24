package dev.mirror.helper;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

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
    private static final Pattern NUMBER = Pattern.compile(" #([0-9]+) ");

    private PhoneDump() {}

    /** The lines of one display, or null when there is no such display. */
    private static List<String> display(long id, String dump) {
        for (String block : dump.split("(?m)^Display #")) {
            if (block.startsWith(id + " ")) return Arrays.asList(block.split("\n"));
        }
        return null;
    }

    /** The activity in front, such as "com.example/.Main", or null. */
    static String front(long display, String dump) {
        List<String> lines = display(display, dump);
        if (lines == null) return null;
        for (String line : lines) {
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

    /**
     * True when a task on any display belongs to the app or holds one of its activities. A new start would
     * bring that task to the display of the check. DeskTasks.holds does the same for mirror-desk.
     */
    static boolean isOpen(String app, String dump) {
        // The phone's own display is always there.
        if (display(0, dump) == null) throw new IllegalArgumentException("cannot read which apps are open on the phone");
        boolean inTask = false;
        for (String line : dump.split("\n")) {
            String text = line.stripLeading();
            if (text.startsWith("* Task{")) {
                inTask = true;
                // A=10220:com.example is the task's affinity. It is there without an activity too.
                if (text.matches(".* A=[0-9]+:" + Pattern.quote(app) + "[ }].*")) return true;
            } else if (line.length() - text.length() <= 2) {
                // The next display, or the lines about the whole phone after the tasks.
                inTask = false;
            } else if (inTask && holds(app, line)) {
                return true;
            }
        }
        return false;
    }

    private static boolean holds(String app, String line) {
        return line.contains("ActivityRecord{") && line.contains(" " + app + "/");
    }

    /** The numbers of the app's tasks on one display, front first. */
    static List<Integer> tasks(String app, long display, String dump) {
        List<Integer> found = new ArrayList<>();
        List<String> lines = display(display, dump);
        if (lines == null) return found;
        int task = -1;
        for (String line : lines) {
            if (line.startsWith("  * Task{")) {
                Matcher number = NUMBER.matcher(line);
                task = number.find() ? Integer.parseInt(number.group(1)) : -1;
            } else if (task >= 0 && holds(app, line)) {
                found.add(task);
                task = -1;
            }
        }
        return found;
    }

    /**
     * Whether a check may end the task that it started on this display. Not when the owner took it over: it
     * left a display that still exists, or it is what the phone itself shows now. A display that closed
     * moved it, and then it is still the check's.
     */
    static boolean mayEnd(int task, String app, long display, String dump) {
        if (display(display, dump) != null) return tasks(app, display, dump).contains(task);
        List<Integer> onPhone = tasks(app, 0, dump);
        return onPhone.contains(task) && !(onPhone.get(0) == task && isInFront(app, 0, dump));
    }
}
