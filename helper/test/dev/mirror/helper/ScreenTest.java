package dev.mirror.helper;

import dev.mirror.link.LinkMessages.BackResult;
import dev.mirror.link.LinkMessages.BarsReserved;
import dev.mirror.link.LinkMessages.EndReason;
import dev.mirror.link.LinkMessages.FrontApp;
import dev.mirror.link.LinkMessages.HiddenResult;
import dev.mirror.link.LinkMessages.OpenedOnPhone;
import dev.mirror.link.LinkMessages.PhoneStatus;
import dev.mirror.link.LinkMessages.ReserveBars;
import dev.mirror.link.LinkMessages.TaskOutcome;
import java.util.ArrayDeque;
import java.util.List;

/** What the Mac hears about the screen, and the space for its bars. */
public final class ScreenTest {
    private static final int OURS = 57;

    private final FakeTimers timers = new FakeTimers();
    private final FakeTasks tasks = new FakeTasks();
    private final FakeScreen screen = new FakeScreen();
    private final FakeData data = new FakeData();
    /** Jobs that wait for run(). */
    private final ArrayDeque<Runnable> jobs = new ArrayDeque<>();
    private final FakeChild.Starter starter = new FakeChild.Starter();
    private final SessionRegistry registry = new SessionRegistry(timers, starter,
        new PhoneParts(new FakeHome(), tasks, screen, data, new FakeSound()), new TaskWorkers(jobs::add, jobs::add));
    private final FakeLink link = new FakeLink();
    private final Session session = registry.open(Samples.request(Samples.ID), link);

    private ScreenTest() {
        starter.last().open(OURS);
        run();
    }

    private void run() {
        while (!jobs.isEmpty()) jobs.remove().run();
    }

    private void change() {
        screen.changed.run();
        run();
    }

    private void show(int task, String app) {
        screen.front = new AppScreen.Front(task, app, false, false);
        if (!screen.tasks.contains(task)) screen.tasks.add(task);
        change();
    }

    private void reserve(int top, int bottom) {
        session.screen.reserve(new ReserveBars(top, bottom));
        run();
    }

    private static final FrontApp HOME = new FrontApp(0, "", "", false, false);

    public static void theMacHearsWhichAppIsInFront() {
        ScreenTest test = new ScreenTest();
        Check.equal(HOME, test.link.last(FrontApp.class));
        test.show(11, "com.example.maps");
        Check.equal(new FrontApp(11, "com.example.maps", "Label of com.example.maps", false, false), test.link.last(FrontApp.class));
        // Between two apps nothing is visible.
        int count = test.link.sent.size();
        test.screen.front = null;
        test.change();
        Check.equal(count, test.link.sent.size());
        // The app stays, and a film begins.
        test.screen.front = new AppScreen.Front(11, "com.example.maps", true, true);
        test.change();
        Check.equal(new FrontApp(11, "com.example.maps", "Label of com.example.maps", true, true), test.link.last(FrontApp.class));
    }

    public static void manyEventsCostOneLookAndNoMessage() {
        ScreenTest test = new ScreenTest();
        int count = test.link.sent.size();
        for (int i = 0; i < 20; i++) test.screen.changed.run();
        Check.equal(1, test.jobs.size());
        test.run();
        Check.equal(count, test.link.sent.size());
    }

    public static void aMacThatReturnsHearsItAgain() {
        ScreenTest test = new ScreenTest();
        FakeLink second = new FakeLink();
        test.registry.open(Samples.request(Samples.ID), second);
        test.run();
        Check.equal(HOME, second.last(FrontApp.class));
        Check.equal(test.data.status, second.last(PhoneStatus.class));
    }

    public static void everyTaskGetsSpaceForTheBars() {
        ScreenTest test = new ScreenTest();
        test.screen.tasks.add(11);
        test.reserve(118, 63);
        Check.equal(TaskOutcome.DONE, test.link.last(BarsReserved.class).outcome);
        // One that starts later gets it too, and the first one not twice.
        test.show(12, "com.example.clock");
        Check.equal(List.of("reserve 11 118 63", "reserve 12 118 63"), test.screen.calls);
        test.reserve(100, 50);
        Check.equal(List.of("reserve 11 100 50", "reserve 12 100 50"), test.screen.calls.subList(2, 4));
    }

    public static void anAppThatLeavesGivesTheSpaceBack() {
        ScreenTest test = new ScreenTest();
        test.screen.tasks.addAll(List.of(11, 12));
        test.reserve(118, 63);
        test.screen.calls.clear();
        test.screen.tasks.remove(Integer.valueOf(11));
        test.change();
        Check.equal(List.of("reserve 11 0 0"), test.screen.calls);
        test.screen.calls.clear();
        // The apps go to the phone's own screen at the end, where no Mac draws bars.
        test.tasks.open(OURS, 12, "com.example.clock", true);
        test.session.end(EndReason.CLOSED_BY_MAC);
        test.run();
        Check.equal(List.of("reserve 12 0 0"), test.screen.calls);
        Check.equal(List.of("phone 12"), test.tasks.calls);
        Check.isTrue(test.screen.changed == null && test.data.changed == null, "still listens");
    }

    public static void anAndroidWithoutBarSpaceSaysSo() {
        ScreenTest test = new ScreenTest();
        test.screen.problem = new UnsupportedOperationException("no such call");
        test.reserve(118, 63);
        // Nothing runs yet, so nothing failed.
        Check.equal(TaskOutcome.DONE, test.link.last(BarsReserved.class).outcome);
        test.show(11, "com.example.maps");
        Check.equal(new BarsReserved(TaskOutcome.NOT_SUPPORTED, "no such call"), test.link.last(BarsReserved.class));
        // The rest goes on, and it does not try again with each event.
        Check.equal(11L, test.link.last(FrontApp.class).task);
        int count = test.link.sent.size();
        test.change();
        Check.equal(count, test.link.sent.size());
    }

    public static void hiddenScreensAreFound() {
        ScreenTest test = new ScreenTest();
        test.session.screen.checkHidden();
        test.run();
        Check.equal(new HiddenResult(0, false), test.link.last(HiddenResult.class));
        test.show(11, "com.example.bank");
        test.screen.hidden = true;
        test.session.screen.checkHidden();
        test.run();
        Check.equal(new HiddenResult(11, true), test.link.last(HiddenResult.class));
    }

    public static void backAnswers() {
        ScreenTest test = new ScreenTest();
        test.session.screen.goBack();
        test.run();
        Check.equal(new BackResult(TaskOutcome.DONE, ""), test.link.last(BackResult.class));
        test.screen.problem = new IllegalStateException("nothing to go back from");
        test.session.screen.goBack();
        test.run();
        Check.equal(new BackResult(TaskOutcome.FAILED, "nothing to go back from"), test.link.last(BackResult.class));
    }

    public static void onlyAnAppFromHereOpensOnThePhone() {
        ScreenTest test = new ScreenTest();
        test.screen.tasks.add(11);
        test.reserve(118, 63);
        test.screen.calls.clear();
        test.session.screen.openOnPhone(99);
        test.run();
        Check.equal(TaskOutcome.NOT_ON_DISPLAY, test.link.last(OpenedOnPhone.class).outcome);
        Check.equal(List.of(), test.screen.calls);
        test.session.screen.openOnPhone(11);
        test.run();
        Check.equal(TaskOutcome.DONE, test.link.last(OpenedOnPhone.class).outcome);
        Check.equal(List.of("reserve 11 0 0", "phone 11"), test.screen.calls);
    }

    public static void theStatusComesOnceAMinuteAndOnlyWhenItChanged() {
        ScreenTest test = new ScreenTest();
        PhoneStatus first = test.link.last(PhoneStatus.class);
        Check.equal(test.data.status, first);
        test.session.heard(test.link);
        int count = test.link.sent.size();
        test.timers.advance(9_000);
        test.run();
        Check.equal(1, test.data.reads);
        // The cable goes in.
        test.data.status = new PhoneStatus(80, true, 4, PhoneData.NONE, true, "Europe/Berlin");
        test.data.changed.run();
        test.run();
        Check.equal(test.data.status, test.link.last(PhoneStatus.class));
        Check.equal(count + 1, test.link.sent.size());
        for (int i = 0; i < 7; i++) {
            test.session.heard(test.link);
            test.timers.advance(9_000);
            test.run();
        }
        Check.equal(3, test.data.reads);
        Check.equal(count + 1, test.link.sent.size());
    }

    public static void wifiHasFiveSteps() {
        String connected = "Wifi is enabled\nWifi is connected to \"x\"\nWifiInfo: SSID: \"x\", RSSI: %d, Link speed: 130Mbps";
        int[][] cases = {{-40, 4}, {-55, 4}, {-56, 3}, {-70, 2}, {-80, 1}, {-90, 0}, {-127, PhoneData.NONE}, {0, PhoneData.NONE}};
        for (int[] each : cases) Check.equal(each[1], StatusText.wifi(String.format(connected, each[0])));
        Check.equal(PhoneData.NONE, StatusText.wifi("Wifi is enabled\nWifi is not connected\nRSSI: -50"));
        Check.equal(PhoneData.NONE, StatusText.wifi(""));
    }

    public static void theClockFollowsTheSettingAndThenTheLanguage() {
        Check.isTrue(StatusText.clock24("24\n", false), "24 chosen");
        Check.isTrue(!StatusText.clock24("12\n", true), "12 chosen");
        Check.isTrue(StatusText.clock24("null\n", true) && !StatusText.clock24("null\n", false), "left to the language");
        Check.equal(PhoneData.NONE, StatusText.level(101, 100));
        Check.equal(PhoneData.NONE, StatusText.level(-1, 4));
        Check.equal(3, StatusText.level(3, 4));
    }
}
