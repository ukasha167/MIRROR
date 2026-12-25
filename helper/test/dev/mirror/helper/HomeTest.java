package dev.mirror.helper;

import dev.mirror.link.LinkMessages.EndReason;
import dev.mirror.link.LinkMessages.HomeOutcome;
import dev.mirror.link.LinkMessages.HomeResult;
import java.util.Arrays;
import java.util.List;
import java.util.concurrent.SynchronousQueue;
import java.util.concurrent.TimeUnit;

/** Mirror Home: when a session starts it, and how Android's answer is read. */
public final class HomeTest {
    private static final HomeResult OPENED = new HomeResult(HomeOutcome.OPENED, "");

    private final FakeTimers timers = new FakeTimers();
    private final FakeHome home = new FakeHome();
    private final FakeChild.Starter starter = new FakeChild.Starter();
    private final SessionRegistry registry = new SessionRegistry(timers, starter, Samples.phone(home),
        new TaskWorkers(Runnable::run, Runnable::run));
    private final FakeLink link = new FakeLink();
    private final Session session = registry.open(Samples.request(Samples.ID), link);
    private final FakeChild child = starter.last();

    public static void aRequestWaitsForTheDisplay() {
        HomeTest test = new HomeTest();
        test.session.openHome(test.link);
        Check.equal(List.of(), test.home.displays());
        test.child.open(57);
        Check.equal(List.of(57), test.home.displays());
        test.home.answer(OPENED);
        Check.equal(HomeOutcome.OPENED, test.link.last(HomeResult.class).outcome);
    }

    public static void nobodyAskedSoNothingStarts() {
        HomeTest test = new HomeTest();
        test.child.open(57);
        Check.equal(List.of(), test.home.displays());
    }

    public static void manyRequestsMakeOneMoreStartAndOneAnswer() {
        HomeTest test = new HomeTest();
        test.child.open(57);
        for (int i = 0; i < 20; i++) test.session.openHome(test.link);
        Check.equal(List.of(57), test.home.displays());
        test.home.answer(OPENED);
        Check.equal(null, test.link.last(HomeResult.class));
        Check.equal(List.of(57, 57), test.home.displays());
        test.home.answer(OPENED);
        Check.isTrue(test.link.last(HomeResult.class) != null, "answered");
        Check.equal(2, test.home.displays().size());
    }

    public static void onlyTheNewestConnectionCounts() {
        HomeTest test = new HomeTest();
        test.child.open(57);
        test.session.openHome(test.link);
        FakeLink second = new FakeLink();
        test.session.resume(second);
        test.home.answer(OPENED);
        Check.isTrue(test.link.last(HomeResult.class) == null && second.last(HomeResult.class) != null, "answer");
        test.session.openHome(test.link);
        Check.equal(1, test.home.displays().size());
    }

    public static void anEndedSessionStartsNothing() {
        HomeTest test = new HomeTest();
        test.child.open(57);
        test.session.openHome(test.link);
        test.session.openHome(test.link);
        test.session.end(EndReason.CLOSED_BY_MAC);
        test.home.answer(OPENED);
        test.session.openHome(test.link);
        Check.equal(1, test.home.displays().size());
        Check.equal(null, test.link.last(HomeResult.class));
    }

    public static void theCommandIsAFixedList() {
        Check.equal(Arrays.asList("/system/bin/cmd", "activity", "start-activity", "--display", "57",
            "--activity-single-top", "-d", "mirror-home:57", "-n", "dev.mirror.companion/.home.HomeActivity"), HomeLauncher.command(57));
    }

    public static void androidsAnswers() {
        String starting = "Starting: Intent { cmp=dev.mirror.companion/.home.HomeActivity }\n";
        Check.equal(OPENED, HomeLauncher.result(0, starting));
        Check.equal(OPENED, HomeLauncher.result(0, starting
            + "Warning: Activity not started, intent has been delivered to currently running top-most instance.\n"));
        String missing = "Error type 3\nError: Activity class {dev.mirror.companion/dev.mirror.companion.home.HomeActivity} does not exist.\n";
        Check.equal(HomeOutcome.NOT_INSTALLED, HomeLauncher.result(1, starting + missing).outcome);
        Check.equal(HomeOutcome.NOT_INSTALLED, HomeLauncher.result(0, starting + missing).outcome);
        HomeResult denied = HomeLauncher.result(255, starting
            + "\nException occurred while executing 'start-activity':\njava.lang.SecurityException: Permission Denial\n\tat x\n");
        Check.isTrue(denied.outcome == HomeOutcome.FAILED && denied.detail.startsWith("Exception occurred"), "denied");
        Check.isTrue(HomeLauncher.result(137, "").detail.contains("137"), "killed");
        Check.equal(500, HomeLauncher.result(1, "Error: " + "x".repeat(2000)).detail.length());
    }

    /** One real process, with this computer's shell in place of Android's program. */
    private static HomeResult run(HomeLauncher launcher) throws Exception {
        SynchronousQueue<HomeResult> results = new SynchronousQueue<>();
        launcher.open(57, result -> {
            try {
                results.offer(result, 10, TimeUnit.SECONDS);
            } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
            }
        });
        HomeResult result = results.poll(10, TimeUnit.SECONDS);
        Check.isTrue(result != null, "an answer within 10 s");
        return result;
    }

    private static HomeLauncher shell(Timers timers, String script) {
        return new HomeLauncher(timers, display -> Arrays.asList("/bin/sh", "-c", script, "sh", "" + display), display -> {});
    }

    public static void aProcessIsReadToItsEnd() throws Exception {
        SystemTimers timers = new SystemTimers();
        Check.equal(OPENED, run(shell(timers, "[ $1 = 57 ] && echo Starting")));
        // More than a pipe holds.
        Check.equal(OPENED, run(shell(timers, "head -c 300000 /dev/zero")));
        Check.equal(HomeOutcome.NOT_INSTALLED, run(shell(timers, "echo Error type 3 >&2; exit 1")).outcome);
        HomeLauncher none = new HomeLauncher(timers, display -> List.of("/no/such/program"), display -> {});
        Check.equal(HomeOutcome.FAILED, run(none).outcome);
    }

    public static void aHomeThatRunsComesToTheFrontFirst() throws Exception {
        List<String> order = java.util.Collections.synchronizedList(new java.util.ArrayList<>());
        HomeLauncher launcher = new HomeLauncher(new SystemTimers(), display -> {
            order.add("command " + display);
            return List.of("/bin/sh", "-c", "true");
        }, display -> {
            order.add("reorder " + display);
            throw new UnsupportedOperationException("an older Android");
        });
        Check.equal(OPENED, run(launcher));
        Check.equal(List.of("reorder 57", "command 57"), order);
    }

    public static void aProcessThatHangsIsEnded() throws Exception {
        long start = System.nanoTime();
        Timers hurried = new Timers() {
            private final SystemTimers real = new SystemTimers();

            @Override
            public long nowMs() {
                return real.nowMs();
            }

            @Override
            public Timer after(long delayMs, Runnable body) {
                Check.equal(HomeLauncher.LIMIT_MS, delayMs);
                return real.after(50, body);
            }
        };
        Check.equal(HomeOutcome.FAILED, run(shell(hurried, "exec sleep 30")).outcome);
        HomeLauncher stopped = shell(new SystemTimers(), "exec sleep 30");
        Thread stopping = Threads.start("stop", () -> {
            try {
                Thread.sleep(200);
            } catch (InterruptedException e) {
                return;
            }
            stopped.stop();
        });
        Check.equal(HomeOutcome.FAILED, run(stopped).outcome);
        stopping.join();
        Check.equal(HomeOutcome.FAILED, run(stopped).outcome);
        Check.isTrue(System.nanoTime() - start < 9_000_000_000L, "well before the sleep ends");
    }
}
