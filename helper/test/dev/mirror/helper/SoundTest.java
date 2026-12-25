package dev.mirror.helper;

import dev.mirror.link.LinkMessages.AudioCodec;
import dev.mirror.link.LinkMessages.AudioPacket;
import dev.mirror.link.LinkMessages.EndReason;
import java.util.ArrayDeque;
import java.util.List;

/** The sound follows the device that is in use. */
public final class SoundTest {
    private static final int MESSAGE = 122;
    private static final String MAPS = "com.example.maps";

    private final FakeTimers timers = new FakeTimers();
    private final FakeScreen screen = new FakeScreen();
    private final FakeSound sound = new FakeSound();
    private final ArrayDeque<Runnable> jobs = new ArrayDeque<>();
    private final FakeChild.Starter starter = new FakeChild.Starter();
    private final SessionRegistry registry = new SessionRegistry(timers, starter,
        new PhoneParts(new FakeHome(), new FakeTasks(), screen, new FakeData(), sound), new TaskWorkers(jobs::add, jobs::add));
    private final FakeLink link = new FakeLink();
    private final Session session;
    private final FakeChild child;

    private SoundTest(boolean canSwitch) {
        sound.canSwitch = canSwitch;
        session = registry.open(Samples.request(Samples.ID), link);
        child = starter.last();
        child.open(57);
        run();
    }

    private SoundTest() {
        this(true);
    }

    private void run() {
        while (!jobs.isEmpty()) jobs.remove().run();
    }

    private void pass(long ms) {
        session.heard(link);
        timers.advance(ms);
        run();
    }

    private void show(String app) {
        screen.front = app.isEmpty() ? AppScreen.Front.HOME : new AppScreen.Front(11, app, false, false);
        screen.changed.run();
        run();
    }

    private void touchPhone() {
        Runnable touched = sound.touched;
        sound.touched = null;
        touched.run();
        run();
    }

    /** A finger that goes down in the window. */
    private void click() {
        byte[] touch = new byte[32];
        touch[0] = 2;
        session.sendToChild(link, touch);
        run();
    }

    private void expect(boolean onPhone, int... silent) {
        Check.equal(ControlMessages.setSoundOnPhone(onPhone, silent), child.last(MESSAGE));
    }

    private int moves() {
        return child.count(MESSAGE);
    }

    public static void aTouchOnThePhoneTakesTheSoundAndAClickReturnsIt() {
        SoundTest test = new SoundTest();
        Check.equal(0, test.moves());
        test.touchPhone();
        test.expect(true);
        Check.equal(List.of(), test.sound.calls);
        // While the phone plays, nobody waits for its touches.
        Check.isTrue(test.sound.touched == null, "still waits for a touch");
        test.pass(600);
        test.click();
        test.expect(false);
        Check.equal(2, test.moves());
        test.click();
        Check.equal(2, test.moves());
        test.pass(600);
        test.touchPhone();
        test.expect(true);
    }

    public static void aLockedPhoneDoesNotTakeIt() {
        SoundTest test = new SoundTest();
        test.sound.locked = true;
        test.touchPhone();
        Check.equal(0, test.moves());
        Check.isTrue(test.sound.touched == null, "looks at every touch in a pocket");
        test.pass(500);
        test.sound.locked = false;
        test.touchPhone();
        test.expect(true);
    }

    public static void lockingThePhoneGivesItToTheMac() {
        SoundTest test = new SoundTest();
        test.touchPhone();
        test.pass(600);
        test.sound.lockChanged.run();
        test.run();
        test.expect(true);
        test.sound.locked = true;
        test.sound.lockChanged.run();
        test.run();
        test.expect(false);
    }

    public static void twoMovesAreHalfASecondApart() {
        SoundTest test = new SoundTest();
        test.touchPhone();
        test.click();
        test.click();
        test.expect(true);
        test.pass(499);
        test.expect(true);
        test.pass(1);
        test.expect(false);
        Check.equal(2, test.moves());
        test.pass(499);
        Check.isTrue(test.sound.touched == null, "a touch would move it at once");
        test.pass(1);
        Check.isTrue(test.sound.touched != null, "waits for no touch");
    }

    public static void theAppOnTheMacPausesAndStaysSilentOnThePhone() {
        SoundTest test = new SoundTest();
        test.show(MAPS);
        test.touchPhone();
        test.expect(true, 10_000 + MAPS.length());
        Check.equal(List.of("pause " + MAPS), test.sound.calls);
        // It moves to the phone's own screen, where it may play.
        test.show("");
        test.expect(true);
        test.show("com.example.gone");
        test.expect(true);
    }

    private void openOnPhone(int task) {
        screen.tasks.remove(Integer.valueOf(task));
        screen.onPhone = task;
        show("");
    }

    public static void musicGoesOnWhenItsAppIsOpenedOnThePhone() {
        for (boolean plays : new boolean[] {true, false}) {
            SoundTest test = new SoundTest();
            test.sound.plays = plays;
            test.screen.tasks.add(11);
            test.show(MAPS);
            test.touchPhone();
            test.openOnPhone(11);
            // First everybody may be heard, then the player goes on.
            test.expect(true);
            Check.equal(List.of("pause " + MAPS), test.sound.calls);
            test.pass(SessionSound.RULE_MS);
            Check.equal(plays ? List.of("pause " + MAPS, "play " + MAPS) : List.of("pause " + MAPS), test.sound.calls);
        }
        SoundTest late = new SoundTest();
        late.screen.tasks.add(11);
        late.show(MAPS);
        late.touchPhone();
        late.pass(6_000);
        late.pass(6_000);
        late.openOnPhone(11);
        late.pass(SessionSound.RULE_MS);
        Check.equal(List.of("pause " + MAPS), late.sound.calls);
    }

    public static void anAppOnThePhoneIsHeardAlsoWhenNobodySaysWhatIsInFrontNow() {
        SoundTest test = new SoundTest();
        test.screen.tasks.add(11);
        test.show(MAPS);
        test.touchPhone();
        test.expect(true, test.sound.uid(MAPS));
        test.screen.tasks.clear();
        test.screen.onPhone = 11;
        test.screen.front = null;
        test.screen.changed.run();
        test.run();
        test.expect(true);
    }

    public static void anAppOpenedAgainGoesToTheDeviceThatWasTouched() {
        SoundTest test = new SoundTest();
        test.screen.tasks.add(11);
        test.show(MAPS);
        // From Mirror Home: it stays.
        test.click();
        test.screen.opened.accept(11);
        test.run();
        Check.equal(List.of(), test.screen.calls);
        // From the phone's media player.
        test.touchPhone();
        test.screen.opened.accept(99);
        test.run();
        Check.equal(List.of(), test.screen.calls);
        test.screen.opened.accept(11);
        test.run();
        Check.equal(List.of("phone 11"), test.screen.calls);
        // A click counts at once, also while the sound still rests.
        test.screen.tasks.add(12);
        test.click();
        test.screen.opened.accept(12);
        test.run();
        Check.equal(List.of("phone 11"), test.screen.calls);
    }

    public static void thePointerAloneIsNoUse() {
        SoundTest test = new SoundTest();
        test.touchPhone();
        test.pass(600);
        byte[] move = new byte[32];
        move[0] = 2;
        move[1] = 7;
        test.session.sendToChild(test.link, move);
        test.session.sendToChild(test.link, ControlMessages.resizeDisplay(1, 2, 3));
        test.expect(true);
        test.session.openHome(test.link);
        test.expect(false);
    }

    public static void theMacHearsNothingWhileThePhonePlays() throws Exception {
        SoundTest test = new SoundTest();
        AudioQueue queue = test.session.attachAudio(() -> {});
        test.child.events.audioConfig(AudioCodec.PCM, new byte[0]);
        queue.take();
        byte[] loud = {0, 50, 0, 50};
        test.touchPhone();
        test.child.events.audioPacket(1, loud);
        test.pass(600);
        test.click();
        test.child.events.audioPacket(2, loud);
        Check.equal(Session.frame(new AudioPacket(2, loud)), queue.take());
    }

    public static void whatTheMacPlayedPausesWhenItGoes() {
        SoundTest test = new SoundTest();
        test.session.end(EndReason.CLOSED_BY_MAC);
        Check.isTrue(!test.child.stopped, "the phone plays before the music paused");
        test.run();
        Check.equal(List.of("pause all"), test.sound.calls);
        Check.isTrue(test.child.stopped, "still runs");
        Check.isTrue(test.sound.touched == null && test.sound.lockChanged == null, "still listens");
        test.timers.advance(2_000);
        test.run();
        Check.isTrue(test.sound.touched == null, "listens again");
    }

    public static void aSilentMacPausesItToo() {
        SoundTest test = new SoundTest();
        test.timers.advance(Session.SILENT_MS);
        test.run();
        Check.equal(List.of("pause all"), test.sound.calls);
    }

    public static void whatThePhonePlaysGoesOnWhenTheMacGoes() {
        SoundTest test = new SoundTest();
        test.touchPhone();
        test.timers.advance(Session.SILENT_MS);
        test.session.end(EndReason.CLOSED_BY_MAC);
        test.run();
        Check.equal(List.of(), test.sound.calls);
    }

    public static void anOldAndroidKeepsItOnTheMac() {
        SoundTest test = new SoundTest(false);
        Check.isTrue(test.sound.touched == null && test.sound.lockChanged == null, "listens for nothing");
        test.session.end(EndReason.CLOSED_BY_MAC);
        test.run();
        Check.equal(List.of("pause all"), test.sound.calls);
    }

    public static void touchScreensAreFound() {
        String text = "add device 1: /dev/input/event5\n  name:     \"buzzer\"\n  events:\n    FF  (0015): 0050\n  input props:\n    <none>\n"
            + "add device 2: /dev/input/event4\n  name:     \"touch\"\n  events:\n    ABS (0003): 0034  : value 0, min 0\n"
            + "                0035  : value 0, min 0, max 1439\n  input props:\n    INPUT_PROP_DIRECT\n"
            + "add device 3: /dev/input/event7\n  name:     \"touchpad\"\n  events:\n    ABS (0003): 0035  : value 0, min 0\n  input props:\n    INPUT_PROP_POINTER\n"
            + "add device 4: /tmp/x\n    ABS (0003): 0035  : value 0, min 0\n    INPUT_PROP_DIRECT\n";
        Check.equal(List.of("/dev/input/event4"), TouchScreens.parse(text));
        Check.equal(List.of(), TouchScreens.parse(""));
    }
}
