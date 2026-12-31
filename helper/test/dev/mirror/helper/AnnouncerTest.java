package dev.mirror.helper;

import java.util.ArrayList;
import java.util.List;

/** Who asks the app to announce the helper, and when it asks again. */
public final class AnnouncerTest {
    private static final class FakeApp implements Announcer.App {
        final List<Integer> ports = new ArrayList<>();
        Runnable died;
        RuntimeException failure;

        @Override
        public void announce(int port, Runnable died) {
            ports.add(port);
            if (failure != null) throw failure;
            this.died = died;
        }
    }

    private final FakeApp app = new FakeApp();
    private int announced;
    private final FakeTimers timers = new FakeTimers();
    private final Announcer announcer = new Announcer(app, 47113, Runnable::run, timers, () -> announced++);

    public static void asksAgainWhenTheAppEnded() {
        AnnouncerTest test = new AnnouncerTest();
        test.announcer.start();
        assert test.app.ports.equals(List.of(47113));
        assert test.timers.pending() == 0 : "nothing wakes the phone while the app lives";
        test.app.died.run();
        test.timers.advance(Announcer.FIRST_PAUSE_MS - 1);
        assert test.app.ports.size() == 1;
        test.timers.advance(1);
        assert test.app.ports.equals(List.of(47113, 47113));
        assert test.announced == 2 : "the page of the app hears that it runs again";
    }

    public static void waitsLongerEachTimeAndShortAgainAfterAGoodHour() {
        AnnouncerTest test = new AnnouncerTest();
        test.app.failure = new IllegalStateException("no");
        test.announcer.start();
        // 2 s, 4 s, 8 s and so on, then every 30 minutes.
        test.timers.advance(14_000);
        assert test.app.ports.size() == 4 : test.app.ports.size();
        test.timers.advance(24 * 3_600_000L);
        assert test.app.ports.size() < 65 : test.app.ports.size() + " tries in a day";
        assert test.timers.pending() == 1;

        test.app.failure = null;
        test.timers.advance(Announcer.LONGEST_PAUSE_MS);
        test.timers.advance(Announcer.HEALTHY_MS);
        int before = test.app.ports.size();
        test.app.died.run();
        test.timers.advance(Announcer.FIRST_PAUSE_MS);
        assert test.app.ports.size() == before + 1;
    }

    public static void givesUpWithoutAnApp() {
        AnnouncerTest test = new AnnouncerTest();
        test.app.failure = new UnsupportedOperationException("The phone has no such provider.");
        test.announcer.start();
        assert test.app.ports.size() == 1 && test.timers.pending() == 0;
    }
}
