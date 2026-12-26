package dev.mirror.helper;

import dev.mirror.link.LinkMessages.AppDepth;
import dev.mirror.link.LinkMessages.BackGesture;
import dev.mirror.link.LinkMessages.BackResult;
import dev.mirror.link.LinkMessages.BackTarget;
import dev.mirror.link.LinkMessages.TaskOutcome;
import dev.mirror.link.LinkMessages.TouchpadAction;
import java.util.ArrayDeque;
import java.util.List;

/** The swipe back that the app follows. */
public final class BackTest {
    private final FakeScreen screen = new FakeScreen();
    /** Jobs that wait for run(). */
    private final ArrayDeque<Runnable> jobs = new ArrayDeque<>();
    private final FakeChild.Starter starter = new FakeChild.Starter();
    private final SessionRegistry registry = new SessionRegistry(new FakeTimers(), starter,
        new PhoneParts(new FakeHome(), new FakeTasks(), screen, new FakeData(), new FakeSound()), new TaskWorkers(jobs::add, jobs::add));
    private final FakeLink link = new FakeLink();
    private final Session session = registry.open(Samples.request(Samples.ID), link);

    private BackTest() {
        starter.last().open(57);
        run();
        screen.calls.clear();
    }

    private void run() {
        while (!jobs.isEmpty()) jobs.remove().run();
    }

    private void swipe(TouchpadAction action, int progress) {
        session.screen.back.swipe(new BackGesture(action, true, progress, 200, progress, true));
    }

    private void check(String... calls) {
        run();
        Check.equal(List.of(calls), screen.calls);
    }

    public static void theAppFollowsAndGoesBack() {
        BackTest test = new BackTest();
        test.swipe(TouchpadAction.BEGIN, 1);
        test.swipe(TouchpadAction.MOVE, 2);
        test.check("swipe 57 1", "move 2");
        Check.equal(null, test.link.last(BackResult.class));
        test.swipe(TouchpadAction.MOVE, 3);
        test.swipe(TouchpadAction.END, 3);
        test.check("swipe 57 1", "move 2", "move 3", "commit");
        Check.equal(new BackResult(TaskOutcome.DONE, ""), test.link.last(BackResult.class));
        // Steps after the end belong to nothing.
        test.swipe(TouchpadAction.MOVE, 4);
        test.swipe(TouchpadAction.STOP, 4);
        test.check("swipe 57 1", "move 2", "move 3", "commit");
    }

    public static void theMacHearsWhereBackLeads() {
        BackTest test = new BackTest();
        test.screen.front = new AppScreen.Front(11, "com.example.maps", false, false, 2);
        test.screen.previous = true;
        test.swipe(TouchpadAction.BEGIN, 1);
        test.run();
        Check.equal(new BackTarget(11, true), test.link.last(BackTarget.class));
        test.screen.problem = new IllegalStateException("nothing to go back from");
        test.session.screen.back.swipe(new BackGesture(TouchpadAction.BEGIN, true, 1, 1, 1, true));
        test.run();
        Check.equal(new BackTarget(0, false), test.link.last(BackTarget.class));
    }

    public static void theMacHearsHowManyScreensAnAppHas() {
        BackTest test = new BackTest();
        for (int screens : new int[] {1, 2, 2, 1}) {
            test.screen.front = new AppScreen.Front(11, "com.example.maps", false, false, screens);
            test.screen.changed.run();
            test.run();
            Check.equal(new AppDepth(11, screens), test.link.last(AppDepth.class));
        }
        Check.equal(3L, test.link.sent.stream().filter(each -> each instanceof AppDepth).count());
    }

    public static void aBusyWorkerSkipsOldSteps() {
        BackTest test = new BackTest();
        test.swipe(TouchpadAction.BEGIN, 1);
        for (int progress = 2; progress < 50; progress++) test.swipe(TouchpadAction.MOVE, progress);
        test.swipe(TouchpadAction.STOP, 50);
        test.check("swipe 57 1", "move 49", "cancel");
        Check.equal(null, test.link.last(BackResult.class));
    }

    public static void aSwipeThatCannotStartSaysSoAtItsEnd() {
        BackTest test = new BackTest();
        test.screen.problem = new UnsupportedOperationException("no such call");
        test.swipe(TouchpadAction.BEGIN, 1);
        test.swipe(TouchpadAction.MOVE, 2);
        test.check();
        Check.equal(null, test.link.last(BackResult.class));
        test.swipe(TouchpadAction.END, 2);
        test.check();
        Check.equal(new BackResult(TaskOutcome.NOT_SUPPORTED, "no such call"), test.link.last(BackResult.class));
        test.screen.problem = null;
        test.swipe(TouchpadAction.BEGIN, 3);
        test.swipe(TouchpadAction.STOP, 3);
        test.check("swipe 57 3", "cancel");
    }

    public static void anotherConnectionCancelsItAndItsEndStillGoesBack() {
        BackTest test = new BackTest();
        test.swipe(TouchpadAction.BEGIN, 1);
        FakeLink second = new FakeLink();
        test.session.resume(second);
        test.swipe(TouchpadAction.MOVE, 2);
        test.check("swipe 57 1", "cancel");
        test.swipe(TouchpadAction.END, 2);
        test.check("swipe 57 1", "cancel", "swipe 57 2", "commit");
        Check.equal(new BackResult(TaskOutcome.DONE, ""), second.last(BackResult.class));
    }

    public static void aLostConnectionAndTheEndOfTheSessionCancelIt() {
        BackTest test = new BackTest();
        test.swipe(TouchpadAction.BEGIN, 1);
        test.session.lost(test.link);
        test.check("swipe 57 1", "cancel");
        test = new BackTest();
        test.swipe(TouchpadAction.BEGIN, 1);
        test.run();
        test.session.end(dev.mirror.link.LinkMessages.EndReason.CLOSED_BY_MAC);
        test.check("swipe 57 1", "cancel");
    }
}
