package dev.mirror.helper;

import dev.mirror.link.LinkMessages.EndReason;
import dev.mirror.link.LinkMessages.HardKeyboard;
import dev.mirror.link.LinkMessages.HardKeys;

/** The keyboard that Android takes for a real one. No key may stay down after the Mac has gone. */
public final class KeysTest {
    private static final int W = 0x1a;
    private static final int SHIFT = 2;

    private final FakeTimers timers = new FakeTimers();
    private final FakeChild.Starter starter = new FakeChild.Starter();
    private final FakeLink link = new FakeLink();
    private final Session session;

    private KeysTest(boolean allowed) {
        PhoneParts phone = new PhoneParts(new FakeHome(), new FakeTasks(), new FakeScreen(), new FakeData(), new FakeSound(),
            new FakeApps(), SharedKeyboard.none(), allowed);
        session = new SessionRegistry(timers, starter, phone, new TaskWorkers(Runnable::run, Runnable::run)).open(Samples.request(Samples.ID), link);
        starter.last().open(57);
    }

    private static HardKeys keys(int modifiers, int... keys) {
        byte[] bytes = new byte[keys.length];
        for (int i = 0; i < keys.length; i++) bytes[i] = (byte) keys[i];
        return new HardKeys(modifiers, false, bytes);
    }

    private byte[] report() {
        return starter.last().last(13);
    }

    private int reports() {
        return starter.last().count(13);
    }

    private static byte[] up() {
        return SessionKeys.report(0);
    }

    public static void theKeyboardComesWithTheDisplay() {
        KeysTest test = new KeysTest(true);
        byte[] create = test.starter.last().last(12);
        Check.equal(null, ControlMessages.problem(create));
        Check.equal(1, test.starter.last().count(12));
        Check.isTrue(test.link.last(HardKeyboard.class).ready, "the Mac hears of it");
        // The next Mac connection hears it too, and the keyboard stays the same one.
        FakeLink next = new FakeLink();
        test.session.resume(next);
        Check.isTrue(next.last(HardKeyboard.class).ready, "the next connection hears of it");
        Check.equal(1, test.starter.last().count(12));
    }

    public static void aPhoneThatCannotHaveOneSaysNothing() {
        KeysTest test = new KeysTest(false);
        test.session.keys.press(keys(0, W));
        Check.equal(0, test.starter.last().count(12));
        Check.equal(0, test.reports());
        Check.equal(null, test.link.last(HardKeyboard.class));
    }

    public static void aReportNamesAllKeysThatAreDown() {
        KeysTest test = new KeysTest(true);
        test.session.keys.press(keys(SHIFT, W, 4));
        Check.equal(new byte[] {13, 0, 1, 0, 8, SHIFT, 0, W, 4, 0, 0, 0, 0}, test.report());
        Check.equal(null, ControlMessages.problem(test.report()));
        test.session.keys.press(keys(0));
        Check.equal(up(), test.report());
    }

    public static void keysStayDownWhileTheMacAnswersAndGoUpInSilence() {
        KeysTest test = new KeysTest(true);
        test.session.keys.press(keys(0, W));
        for (int i = 0; i < 10; i++) {
            test.timers.advance(500);
            test.session.heard(test.link);
        }
        Check.equal(1, test.reports());
        test.timers.advance(SessionKeys.SILENT_MS - 1);
        Check.equal(1, test.reports());
        test.timers.advance(1);
        Check.equal(up(), test.report());
        test.timers.advance(5_000);
        Check.equal(2, test.reports());
        // The Mac is back, and the key repeats there.
        test.session.keys.press(keys(0, W));
        Check.equal(SessionKeys.report(0, (byte) W), test.report());
    }

    public static void keysGoUpWithTheConnection() {
        KeysTest test = new KeysTest(true);
        test.session.keys.press(keys(SHIFT));
        test.session.lost(test.link);
        Check.equal(up(), test.report());
        test.session.resume(test.link);
        Check.equal(2, test.reports());
        test.session.keys.press(keys(0, W));
        FakeLink next = new FakeLink();
        test.session.resume(next);
        Check.equal(up(), test.report());
        // The old connection closes later, and its end does not count.
        test.session.keys.press(keys(0, W));
        test.session.lost(test.link);
        Check.equal(SessionKeys.report(0, (byte) W), test.report());
    }

    public static void capsLockFollowsTheMacBeforeTheNextKey() {
        KeysTest test = new KeysTest(true);
        test.session.keys.press(new HardKeys(0, true, new byte[0]));
        Check.equal(1, test.reports());
        test.session.keys.press(new HardKeys(0, true, new byte[] {W}));
        // Caps Lock down, up, and the key.
        Check.equal(4, test.reports());
        test.session.keys.press(new HardKeys(0, true, new byte[] {W, 4}));
        Check.equal(5, test.reports());
        test.session.keys.press(new HardKeys(0, false, new byte[] {4}));
        Check.equal(8, test.reports());
        Check.equal(SessionKeys.report(0, (byte) 4), test.report());
    }

    public static void nothingIsSentAfterTheEnd() {
        KeysTest test = new KeysTest(true);
        test.session.keys.press(keys(0, W));
        test.session.end(EndReason.CLOSED_BY_MAC);
        test.session.keys.press(keys(0, W));
        test.timers.advance(5_000);
        Check.equal(1, test.reports());
    }

    public static void wrongKeysAreRefused() {
        Check.equal(null, SessionKeys.problem(keys(7, 4, 5, 6, 7, 8, SessionKeys.LARGEST_KEY)));
        Check.equal(null, SessionKeys.problem(keys(0)));
        for (HardKeys bad : new HardKeys[] {keys(0, 4, 5, 6, 7, 8, 9, 10), keys(0, 0), keys(0, 3), keys(0, 0x66), keys(0, 0xe0)}) {
            Check.isTrue(SessionKeys.problem(bad) != null, bad.toString());
        }
    }
}
