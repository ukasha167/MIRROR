package dev.mirror.helper;

import dev.mirror.link.LinkMessages.EndReason;
import dev.mirror.link.LinkMessages.GetTaskPicture;
import dev.mirror.link.LinkMessages.HomeOutcome;
import dev.mirror.link.LinkMessages.HomeResult;
import dev.mirror.link.LinkMessages.TaskAction;
import dev.mirror.link.LinkMessages.TaskCommand;
import dev.mirror.link.LinkMessages.TaskInfo;
import dev.mirror.link.LinkMessages.TaskList;
import dev.mirror.link.LinkMessages.TaskOutcome;
import dev.mirror.link.LinkMessages.TaskPicture;
import dev.mirror.link.LinkMessages.TaskResult;
import java.util.ArrayDeque;
import java.util.List;

/** The App Switcher: what the Mac may see and change, and when pictures are taken. */
public final class TasksTest {
    private static final int OURS = 57;
    private static final int OTHER = 58;
    /** A task on a display that another program made. */
    private static final int FOREIGN = 99;

    private final FakeTimers timers = new FakeTimers();
    private final FakeHome home = new FakeHome();
    private final FakeTasks tasks = new FakeTasks();
    /** Jobs that wait for run(). */
    private final ArrayDeque<Runnable> jobs = new ArrayDeque<>();
    private final FakeChild.Starter starter = new FakeChild.Starter();
    private final SessionRegistry registry =
        new SessionRegistry(timers, starter, new PhoneParts(home, tasks, new FakeScreen(), new FakeData(), new FakeSound()), new TaskWorkers(jobs::add, jobs::add));
    private final FakeLink link = new FakeLink();
    private final Session session = registry.open(Samples.request(Samples.ID), link);
    private final FakeChild child = starter.last();

    private TasksTest() {
        child.open(OURS);
        run();
        tasks.open(OURS, 11, "com.example.front", true);
        tasks.open(OURS, 12, "com.example.hidden", false);
        tasks.open(OTHER, FOREIGN, "com.example.other", true);
    }

    private void run() {
        while (!jobs.isEmpty()) jobs.remove().run();
    }

    private TaskResult command(int task, TaskAction action) {
        session.tasks.command(new TaskCommand(5, task, action));
        run();
        return link.last(TaskResult.class);
    }

    public static void theListHoldsThisDisplayOnly() {
        TasksTest test = new TasksTest();
        test.tasks.pictured.add(12);
        test.session.tasks.list(4);
        Check.equal(null, test.link.last(TaskList.class));
        test.run();
        Check.equal(List.of(
            new TaskInfo(4, 11, "com.example.front", "Label of com.example.front", true, true),
            new TaskInfo(4, 12, "com.example.hidden", "Label of com.example.hidden", false, true),
            new TaskList(4, TaskOutcome.DONE, 2, "")), test.link.sent.subList(test.link.sent.size() - 3, test.link.sent.size()));
        // A visible app gets a new picture. A hidden one keeps its last.
        Check.equal(List.of("take 11"), test.tasks.calls);
    }

    public static void theListHasTheAppsOfThePhoneToo() {
        TasksTest test = new TasksTest();
        test.tasks.clear(OURS);
        test.tasks.open(OURS, 11, "com.example.front", true);
        test.tasks.openOnPhone(21, "com.example.new", 200);
        test.tasks.openOnPhone(22, "com.example.old", 100);
        for (int i = 0; i < 30; i++) test.tasks.openOnPhone(100 + i, "com.example.older", 50 - i);
        test.session.tasks.list(4);
        test.run();
        Check.equal(1L + SessionTasks.MOST_FROM_PHONE, (long) test.link.last(TaskList.class).count);
        List<Long> order = new java.util.ArrayList<>();
        for (Object message : test.link.sent) if (message instanceof TaskInfo) order.add(((TaskInfo) message).task);
        Check.equal(List.of(11L, 21L, 22L, 100L), order.subList(0, 4));
        // Only what this display shows gets a new picture.
        Check.equal(List.of("take 11"), test.tasks.calls);
    }

    public static void anAppOfThePhoneComesHereAndCanEnd() {
        TasksTest test = new TasksTest();
        test.tasks.openOnPhone(21, "com.example.music", 200);
        Check.equal(TaskOutcome.DONE, test.command(21, TaskAction.BRING_TO_FRONT).outcome);
        Check.equal(List.of("take 11", "here " + OURS + " 21"), test.tasks.calls);
        Check.equal(TaskOutcome.DONE, test.command(21, TaskAction.END).outcome);
        Check.equal("end 21", test.tasks.calls.get(2));
    }

    public static void aForeignTaskIsRefused() {
        TasksTest test = new TasksTest();
        for (TaskAction action : TaskAction.values()) {
            Check.equal(TaskOutcome.NOT_ON_DISPLAY, test.command(FOREIGN, action).outcome);
        }
        test.session.tasks.picture(new GetTaskPicture(6, FOREIGN));
        test.run();
        TaskResult refused = test.link.last(TaskResult.class);
        Check.isTrue(refused.request == 6 && refused.outcome == TaskOutcome.NOT_ON_DISPLAY, "refused");
        Check.equal(null, test.link.last(TaskPicture.class));
        Check.equal(List.of(), test.tasks.calls);
    }

    public static void aTaskThatLeftTheDisplayIsRefused() {
        TasksTest test = new TasksTest();
        test.session.tasks.command(new TaskCommand(5, 11, TaskAction.END));
        // The list the Mac has is older than the moment the command runs.
        test.tasks.clear(OURS);
        test.run();
        Check.equal(TaskOutcome.NOT_ON_DISPLAY, test.link.last(TaskResult.class).outcome);
        Check.equal(List.of(), test.tasks.calls);
    }

    public static void picturesHaveTheirSize() {
        TasksTest test = new TasksTest();
        test.tasks.pictured.add(12);
        test.session.tasks.picture(new GetTaskPicture(6, 12));
        test.run();
        Check.equal(new TaskPicture(6, 12, 369, 800, new byte[] {1, 2}, new byte[] {7}), test.link.last(TaskPicture.class));
    }

    public static void anAppThatBlocksScreenshotsHasAnEmptyCard() {
        TasksTest test = new TasksTest();
        test.tasks.blocked.add(11);
        test.session.tasks.list(4);
        test.session.tasks.picture(new GetTaskPicture(6, 11));
        test.run();
        Check.isTrue(!((TaskInfo) test.link.sent.get(test.link.sent.size() - 4)).hasPicture, "no picture in the list");
        Check.equal(new TaskPicture(6, 11, 0, 0, new byte[0], new byte[] {7}), test.link.last(TaskPicture.class));
        Check.equal(null, test.link.last(TaskResult.class));
    }

    public static void aSwitchTakesAPictureFirst() {
        TasksTest test = new TasksTest();
        Check.equal(TaskOutcome.DONE, test.command(12, TaskAction.BRING_TO_FRONT).outcome);
        Check.equal(List.of("take 11", "front 12"), test.tasks.calls);
        Check.equal(TaskOutcome.DONE, test.command(12, TaskAction.END).outcome);
        Check.equal("end 12", test.tasks.calls.get(2));
        // Nothing gets covered when the app is in front already.
        test.command(11, TaskAction.BRING_TO_FRONT);
        Check.equal(List.of("front 11"), test.tasks.calls.subList(3, test.tasks.calls.size()));
    }

    public static void homeAndAnAppThatStartsWaitForAPicture() {
        TasksTest test = new TasksTest();
        test.session.openHome(test.link);
        Check.equal(List.of(), test.home.displays());
        test.run();
        Check.equal(List.of("take 11"), test.tasks.calls);
        Check.equal(List.of(OURS), test.home.displays());

        byte[] start = ControlMessages.startApp("com.example.next");
        test.session.sendToChild(test.link, start);
        Check.equal(0, test.child.count(start[0]));
        test.run();
        Check.equal(1, test.child.count(start[0]));
        Check.equal(List.of("take 11", "take 11"), test.tasks.calls);
    }

    public static void aPictureThatHangsHoldsNothingUp() {
        TasksTest test = new TasksTest();
        test.session.openHome(test.link);
        test.timers.advance(SessionTasks.PICTURE_MS);
        Check.equal(List.of(OURS), test.home.displays());
        // The job comes back late: Home does not open twice.
        test.run();
        Check.equal(List.of(OURS), test.home.displays());
        test.home.answer(new HomeResult(HomeOutcome.OPENED, ""));
        test.tasks.refused = 11;
        test.session.openHome(test.link);
        test.run();
        Check.equal(List.of(OURS, OURS), test.home.displays());
    }

    public static void anEndedSessionSendsItsAppsToTheBackground() {
        TasksTest test = new TasksTest();
        test.session.openHome(test.link);
        test.session.end(EndReason.CLOSED_BY_MAC);
        Check.isTrue(!test.child.stopped, "the display waits for its apps");
        test.tasks.refused = 11;
        test.run();
        Check.isTrue(test.child.stopped, "closed");
        // One that Android refuses does not stop the next, nothing ends, and the late Home does not open.
        Check.equal(List.of("phone 12"), test.tasks.calls);
        Check.equal(List.of(), test.home.displays());
        int sent = test.link.sent.size();
        test.session.tasks.list(4);
        test.run();
        Check.equal(sent, test.link.sent.size());
    }

    public static void appsThatHangDoNotKeepTheDisplay() {
        TasksTest test = new TasksTest();
        test.session.end(EndReason.CLOSED_BY_MAC);
        test.timers.advance(SessionTasks.LEAVE_MS);
        Check.isTrue(test.child.stopped, "closed");
        test.run();
        Check.equal(List.of(), test.tasks.calls);
    }

    public static void aMissingCallIsReported() {
        TasksTest test = new TasksTest();
        test.tasks.problem = new UnsupportedOperationException("no such call");
        test.session.tasks.list(4);
        test.run();
        Check.equal(new TaskList(4, TaskOutcome.NOT_SUPPORTED, 0, "no such call"), test.link.last(TaskList.class));
        test.session.openHome(test.link);
        test.run();
        Check.equal(List.of(OURS), test.home.displays());
        test.tasks.problem = new IllegalStateException("denied");
        Check.equal(TaskOutcome.FAILED, test.command(11, TaskAction.END).outcome);
        test.session.end(EndReason.CLOSED_BY_MAC);
        test.run();
        Check.isTrue(test.child.stopped, "closed");
    }

    public static void anAppTooLargeForTheMemoryDoesNotEndTheHelper() {
        for (Error error : List.of(new OutOfMemoryError("a huge icon"), new StackOverflowError())) {
            TasksTest test = new TasksTest();
            test.tasks.error = error;
            test.session.tasks.picture(new GetTaskPicture(6, 11));
            test.run();
            TaskResult failed = test.link.last(TaskResult.class);
            Check.isTrue(failed.request == 6 && failed.outcome == TaskOutcome.FAILED, "answered");
            // One picture that fails does not take the list away.
            test.session.tasks.list(4);
            test.run();
            Check.equal(TaskOutcome.DONE, test.link.last(TaskList.class).outcome);
            test.session.openHome(test.link);
            test.run();
            Check.equal(List.of(OURS), test.home.displays());
            test.session.end(EndReason.CLOSED_BY_MAC);
            test.run();
            Check.isTrue(test.child.stopped, "closed");
        }
        // Any other Error is a mistake in the helper, and stays visible.
        TasksTest test = new TasksTest();
        test.tasks.error = new AssertionError("a mistake");
        test.session.tasks.picture(new GetTaskPicture(6, 11));
        try {
            test.run();
        } catch (AssertionError e) {
            Check.equal("a mistake", e.getMessage());
            return;
        }
        throw new AssertionError("swallowed");
    }

    public static void aMacThatFloodsIsAnswered() {
        TasksTest test = new TasksTest();
        for (int i = 0; i <= SessionTasks.MOST_JOBS; i++) test.session.tasks.list(i);
        Check.equal(TaskOutcome.FAILED, test.link.last(TaskList.class).outcome);
        Check.equal(SessionTasks.MOST_JOBS, test.jobs.size());
        test.run();
        test.session.tasks.list(40);
        test.run();
        Check.equal(TaskOutcome.DONE, test.link.last(TaskList.class).outcome);
    }

    public static void picturesStaySmall() {
        // Quality 80 is too large, quality 60 fits.
        SmallPicture second = SmallPicture.of(2200, 1376, (width, height, quality) ->
            new byte[quality == 80 ? SmallPicture.LARGEST_BYTES + 1 : 100]);
        Check.isTrue(second.width == 800 && second.height == 500 && second.jpeg.length == 100, "second step");
        // Nothing is made larger than it is.
        SmallPicture small = SmallPicture.of(100, 50, (width, height, quality) -> new byte[1]);
        Check.isTrue(small.width == 100 && small.height == 50, "small");
        Check.equal(null, SmallPicture.of(1080, 2340, (width, height, quality) -> new byte[1 << 20]));
        Check.equal(null, SmallPicture.of(0, 10, (width, height, quality) -> new byte[1]));
    }
}
