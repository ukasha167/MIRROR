package dev.mirror.helper;

import dev.mirror.link.LinkMessage;
import dev.mirror.link.LinkMessages.BackResult;
import dev.mirror.link.LinkMessages.BarsReserved;
import dev.mirror.link.LinkMessages.FrontApp;
import dev.mirror.link.LinkMessages.HiddenResult;
import dev.mirror.link.LinkMessages.OpenedOnPhone;
import dev.mirror.link.LinkMessages.ReserveBars;
import dev.mirror.link.LinkMessages.TaskOutcome;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.Executor;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.function.Consumer;

/**
 * What one session's display shows: which app is in front, the space for the Mac's bars, and Back on a
 * screen that Android hides.
 *
 * Calls return at once. The work runs on one thread, in order, and only there the fields without
 * volatile are used.
 */
final class SessionScreen {
    private static final int[] NO_BARS = {0, 0};

    interface Work {
        void run();
    }

    private final AppScreen screen;
    private final AppTasks tasks;
    private final Executor worker;
    private final Consumer<List<LinkMessage>> send;
    /** Hears the package name of the app in front, "" for Home, on the worker. */
    private final Consumer<String> frontChanged;
    /** One look waits. It will see everything that happens until it runs. */
    private final AtomicBoolean looks = new AtomicBoolean();
    private volatile int displayId = -1;
    private volatile boolean ended;
    private Runnable stopWatching = () -> {};
    private FrontApp sent;
    private int[] bars = NO_BARS;
    /** The space that each task has now. */
    private final Map<Integer, int[]> reserved = new HashMap<>();

    SessionScreen(AppScreen screen, AppTasks tasks, Executor worker, Consumer<List<LinkMessage>> send,
            Consumer<String> frontChanged) {
        this.screen = screen;
        this.tasks = tasks;
        this.worker = worker;
        this.send = send;
        this.frontChanged = frontChanged;
    }

    /** The display exists. */
    void open(int id) {
        displayId = id;
        run("No news about apps", () -> stopWatching = screen.watch(this::look));
        look();
    }

    /** Another connection drives the session, and its Mac knows nothing yet. */
    void resume() {
        run("No resume", () -> sent = null);
        look();
    }

    void reserve(ReserveBars message) {
        run("No space for bars", () -> {
            bars = new int[] {message.top, message.bottom};
            try {
                giveSpace();
                answer(new BarsReserved(TaskOutcome.DONE, ""));
            } catch (RuntimeException e) {
                answer(new BarsReserved(outcome(e), SessionTasks.detail(e)));
            }
        });
    }

    void checkHidden() {
        run("No answer about a hidden screen", () -> {
            AppScreen.Front front = screen.front(displayId);
            boolean isApp = front != null && front.task != 0;
            answer(new HiddenResult(isApp ? front.task : 0, isApp && screen.isHidden(front.task)));
        });
    }

    void goBack() {
        run("No way back", () -> {
            try {
                screen.goBack(displayId);
                answer(new BackResult(TaskOutcome.DONE, ""));
            } catch (RuntimeException e) {
                answer(new BackResult(outcome(e), SessionTasks.detail(e)));
            }
        });
    }

    void openOnPhone(long task) {
        run("An app stays here", () -> {
            try {
                // Read now: the Mac may not reach the owner's other apps.
                if (!screen.tasks(displayId).contains((int) task)) {
                    answer(new OpenedOnPhone(TaskOutcome.NOT_ON_DISPLAY, "Task " + task + " is not on this session's display."));
                    return;
                }
                if (reserved.remove((int) task) != null) screen.reserve((int) task, 0, 0);
                screen.openOnPhone((int) task);
                answer(new OpenedOnPhone(TaskOutcome.DONE, ""));
            } catch (RuntimeException e) {
                answer(new OpenedOnPhone(outcome(e), SessionTasks.detail(e)));
            }
        });
    }

    /** Runs before the apps leave the display: on the phone's own screen they need no space for the Mac. */
    void end() {
        if (ended) return;
        ended = true;
        worker.execute(() -> {
            guarded("Still watching", stopWatching::run);
            stopWatching = () -> {};
            for (int task : reserved.keySet()) guarded("An app keeps space for bars", () -> screen.reserve(task, 0, 0));
            reserved.clear();
        });
    }

    /** Something changed, here or on another display. */
    private void look() {
        if (displayId < 0 || looks.getAndSet(true)) return;
        run("No look at the apps", () -> {
            looks.set(false);
            // First, so that a new app has its space before it draws.
            try {
                giveSpace();
            } catch (RuntimeException e) {
                Trace.log("No space for bars", e);
                bars = NO_BARS;
                answer(new BarsReserved(outcome(e), SessionTasks.detail(e)));
            }
            tellFront();
        });
    }

    private void giveSpace() {
        if (bars[0] + bars[1] == 0 && reserved.isEmpty()) return;
        List<Integer> here = screen.tasks(displayId);
        for (int task : List.copyOf(reserved.keySet())) {
            if (here.contains(task)) continue;
            reserved.remove(task);
            // It moved to the phone's own screen, or it is gone.
            guarded("An app keeps space for bars", () -> screen.reserve(task, 0, 0));
        }
        for (int task : here) {
            int[] has = reserved.getOrDefault(task, NO_BARS);
            if (has[0] == bars[0] && has[1] == bars[1]) continue;
            screen.reserve(task, bars[0], bars[1]);
            reserved.put(task, bars);
        }
    }

    private void tellFront() {
        AppScreen.Front front = screen.front(displayId);
        if (front == null) return;
        boolean isSame = sent != null && sent.app.equals(front.packageName);
        String label = front.task == 0 ? "" : isSame ? sent.label : SessionTasks.shorten(tasks.label(front.packageName));
        FrontApp message = new FrontApp(front.task, front.packageName, label, front.hidesTop, front.hidesBottom);
        if (message.equals(sent)) return;
        sent = message;
        answer(message);
        if (!isSame) frontChanged.accept(message.app);
    }

    private void answer(LinkMessage message) {
        send.accept(List.of(message));
    }

    private void run(String problem, Work work) {
        worker.execute(() -> {
            if (!ended) guarded(problem, work);
        });
    }

    /** An Error on this thread would end the helper, and with it every session. See SessionTasks. */
    static void guarded(String problem, Work work) {
        try {
            work.run();
        } catch (RuntimeException | OutOfMemoryError | StackOverflowError e) {
            Trace.log(problem, e);
        }
    }

    private static TaskOutcome outcome(RuntimeException e) {
        return e instanceof UnsupportedOperationException ? TaskOutcome.NOT_SUPPORTED : TaskOutcome.FAILED;
    }
}
