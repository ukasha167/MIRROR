package dev.mirror.helper;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.nio.file.StandardOpenOption;
import java.util.LinkedHashMap;
import java.util.Map;

/**
 * The apps that the checks open. The phone's owner may have the same ones open, and those stay as they are:
 * check.sh refuses to start then. At the end it ends the tasks of the checks and no other.
 *
 * The file TASKS holds a line for each task and display: "task display app".
 */
final class OwnApps {
    private static final Path TASKS = Paths.get(System.getenv().getOrDefault("TASKS", ""));

    private OwnApps() {}

    private static String dump() throws Exception {
        return PhoneCheck.shell("dumpsys activity activities");
    }

    static void requireClosed(String app) throws Exception {
        if (!PhoneDump.isOpen(app, dump())) return;
        throw new IOException(app + " is open on the phone, and this check would take it over. "
            + "Close that app on the phone (swipe it away in Recents), then run this again.");
    }

    /** Throws unless the app is in front. The error does not name the other one, which is the owner's. */
    static void requireInFront(String app, long display) throws Exception {
        if (PhoneDump.isInFront(app, display, dump())) return;
        throw new IOException(app + " is not in front any more, so the check stopped touching the screen");
    }

    /** Writes down the app's task on this display. Waits up to 5 s for it. */
    static void note(String app, long display) throws Exception {
        for (int i = 0; i < 50; i++) {
            for (int task : PhoneDump.tasks(app, display, dump())) {
                Files.write(TASKS, (task + " " + display + " " + app + "\n").getBytes(StandardCharsets.UTF_8),
                    StandardOpenOption.CREATE, StandardOpenOption.APPEND);
                return;
            }
            Thread.sleep(50);
        }
        System.err.println("note: " + app + " did not open on display " + display);
    }

    /** Ends each task that is still where a check put it, or where its closed display left it. */
    static void endAll() throws Exception {
        if (!Files.exists(TASKS)) return;
        // A new session of a check takes the app over from the one before. Its last display counts.
        Map<Integer, String[]> last = new LinkedHashMap<>();
        for (String line : Files.readAllLines(TASKS)) {
            String[] fields = line.split(" ");
            last.put(Integer.parseInt(fields[0]), fields);
        }
        for (Map.Entry<Integer, String[]> each : last.entrySet()) {
            int task = each.getKey();
            String app = each.getValue()[2];
            String dump = dump();
            if (PhoneDump.mayEnd(task, app, Long.parseLong(each.getValue()[1]), dump)) {
                PhoneCheck.shell("am stack remove " + task);
            } else if (PhoneDump.isOpen(app, dump)) {
                System.err.println("note: " + app + " stays open, because someone uses it on the phone now");
            }
        }
        Files.delete(TASKS);
    }
}
