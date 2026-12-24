package dev.mirror.helper;

import java.io.IOException;
import java.util.ArrayList;
import java.util.List;

/** What the checks on a real phone do with the owner's apps, without a phone. */
public final class PhoneChecksTest {
    private static final String CALCULATOR = "com.example.calculator";
    private static final String CALL = "com.example.phone/.Call";

    private final List<byte[]> sent = new ArrayList<>();
    /** The activity in front on display 57, one for each look. */
    private final List<String> fronts;
    private int looks;
    private final Touches touches = new Touches(1000, 2000, 0, sent::add, this::look);

    private PhoneChecksTest(String... fronts) {
        this.fronts = List.of(fronts);
    }

    private static String dump(String front) {
        return "ACTIVITY MANAGER ACTIVITIES (dumpsys activity activities)\n"
            + "Display #5 (activities from top to bottom):\n"
            + "    topResumedActivity=ActivityRecord{a1 u0 " + CALCULATOR + "/.Main t1}\n"
            + "Display #57 (activities from top to bottom):\n"
            + "  * Task{b2 #2 type=standard A=10001:com.example U=0 visible=true sz=1}\n"
            + "    topResumedActivity=ActivityRecord{b2 u0 " + front + " t2}\n"
            + "Display #0 (activities from top to bottom):\n"
            + "  * Task{c3 #3 type=home U=0 visible=false sz=1}\n";
    }

    private void look() throws IOException {
        String front = fronts.get(Math.min(looks++, fronts.size() - 1));
        if (!PhoneDump.isInFront(CALCULATOR, 57, dump(front))) throw new IOException("not in front");
    }

    public static void theAppInFrontIsReadForOneDisplay() {
        Check.equal(CALL, PhoneDump.front(57, dump(CALL)));
        Check.equal(null, PhoneDump.front(0, dump(CALL)));
        Check.equal(null, PhoneDump.front(7, dump(CALL)));
        Check.equal(null, PhoneDump.front(57, ""));
        Check.isTrue(!PhoneDump.isInFront(CALCULATOR, 57, dump(CALCULATOR + "2/.Main")), "a name that only starts the same");
    }

    public static void nothingIsTappedWhenACallIsInFront() throws Exception {
        PhoneChecksTest test = new PhoneChecksTest(CALCULATOR + "/.Main", CALL);
        test.touches.tap(12, 55);
        Check.equal(2, test.sent.size());
        Check.fails("not in front", () -> test.touches.tap(37, 74));
        Check.equal(2, test.sent.size());
    }

    public static void theDragsStopWhenACallComesToTheFront() throws Exception {
        PhoneChecksTest test = new PhoneChecksTest(CALCULATOR + "/.Main", CALCULATOR + "/.Main", CALL);
        Touches.Scroll scroll = test.touches.scroll(5_000);
        Check.fails("not in front", scroll::finish);
        // Two whole drags: down, 20 moves, up.
        Check.equal(44, test.sent.size());
        Check.equal((byte) 1, test.sent.get(43)[1]);
    }

    private static String task(int id, String app, boolean front) {
        String record = "ActivityRecord{b" + id + " u0 " + app + "/.Main t" + id + "}\n";
        return "  * Task{a" + id + " #" + id + " type=standard A=10001:" + app + " U=0 visible=" + front + " sz=1}\n"
            + (front ? "    topResumedActivity=" + record : "") + "    * Hist  #0: " + record;
    }

    private static String display(int id, String... tasks) {
        return "Display #" + id + " (activities from top to bottom):\n" + String.join("", tasks);
    }

    public static void anAppIsOpenOnAnyDisplay() {
        String dump = display(57, task(1, "com.example.mail", false)) + display(0,
            "  * Task{a2 #2 type=standard A=10160:affinity.name U=0 visible=false sz=2}\n"
            + "    * Hist  #1: ActivityRecord{b2 u0 com.example.pay/.Card t2}\n"
            + "    * Hist  #0: ActivityRecord{b3 u0 com.example.shop/.Main t2}\n"
            + "  * Task{a4 #4 type=undefined U=0 visible=false sz=1}\n"
            + "    * Task{a5 #5 type=standard A=10002:com.example.empty U=0 visible=false sz=0}\n")
            + "\n  mLastPausedActivity: ActivityRecord{c9 u0 com.example.closed/.Main t9}\n";
        for (String app : List.of("com.example.mail", "com.example.pay", "com.example.shop", "com.example.empty")) {
            Check.isTrue(PhoneDump.isOpen(app, dump), app);
        }
        for (String app : List.of("com.example", "com.example.mail2", "com.example.closed", "affinity")) {
            Check.isTrue(!PhoneDump.isOpen(app, dump), app);
        }
        Check.fails("cannot read", () -> PhoneDump.isOpen("com.example.mail", ""));
        Check.fails("cannot read", () -> PhoneDump.isOpen("com.example.mail", "error: device offline"));
        Check.equal(List.of(1), PhoneDump.tasks("com.example.mail", 57, dump));
        Check.equal(List.of(), PhoneDump.tasks("com.example.mail", 0, dump));
    }

    public static void aTaskThatTheOwnerTookOverStays() {
        String behind = task(7, CALCULATOR, false);
        String front = task(7, CALCULATOR, true);
        Check.isTrue(PhoneDump.mayEnd(7, CALCULATOR, 57, display(57, front) + display(0)), "on its display");
        Check.isTrue(PhoneDump.mayEnd(7, CALCULATOR, 57, display(0, task(3, "com.example.mail", true), behind)), "its display closed");
        Check.isTrue(!PhoneDump.mayEnd(7, CALCULATOR, 57, display(57) + display(0, behind)), "it left its display");
        Check.isTrue(!PhoneDump.mayEnd(7, CALCULATOR, 57, display(0, front)), "the phone shows it");
        Check.isTrue(!PhoneDump.mayEnd(8, CALCULATOR, 57, display(57, front) + display(0)), "another task");
        Check.isTrue(!PhoneDump.mayEnd(7, CALCULATOR, 57, display(0)), "gone");
    }
}
