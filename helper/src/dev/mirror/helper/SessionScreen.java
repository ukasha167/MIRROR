package dev.mirror.helper;

import dev.mirror.link.LinkMessage;
import dev.mirror.link.LinkMessages.AppDepth;
import dev.mirror.link.LinkMessages.AppOnPhone;
import dev.mirror.link.LinkMessages.BackResult;
import dev.mirror.link.LinkMessages.BarsReserved;
import dev.mirror.link.LinkMessages.ConfirmOnPhone;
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
    private static final byte[] NO_ICON = {};
    /** An app that left the display shows on the phone's own screen within this time, or it went elsewhere. */
    static final long MOVE_MS = 5_000;
    /**
     * The looks after the last event, each this long after the one before. Android tells that an app comes to the
     * front, and nothing more when the app has drawn. Until then Home counts as visible.
     */
    private static final long[] LATER_MS = {200, 400, 900, 2_500};

    interface Work {
        void run();
    }

    /** What the sound needs to know and what it knows. Every call comes on the worker. */
    interface Listener {
        /** The package name of the app in front, "" for Home. */
        void front(String app);

        /** The app in front was opened on the phone's own screen. */
        void movedToPhone(String app);

        /** True when the phone's own screen was touched last, and not the Mac's window. */
        boolean isPhoneUsed();
    }

    private final AppScreen screen;
    private final AppTasks tasks;
    private final Executor worker;
    private final Timers timers;
    private final Consumer<List<LinkMessage>> send;
    private final Listener listener;
    /** One look waits. It will see everything that happens until it runs. */
    private final AtomicBoolean looks = new AtomicBoolean();
    /** The swipe back from an edge of the window. */
    final SessionBack back;
    private volatile int displayId = -1;
    private volatile boolean ended;
    /** The next look without an event. Guarded by this. */
    private Timers.Timer later;
    private Runnable stopWatching = () -> {};
    private Runnable stopConfirm = () -> {};
    /** The Mac was told that the app in front asks for a fingerprint on the phone. */
    private boolean asks;
    private FrontApp sent;
    private AppDepth depth;
    private static final int[] UNSURE = {-1, -1};
    private int[] bars = NO_BARS;
    /** The space that each task has now. */
    private final Map<Integer, int[]> reserved = new HashMap<>();
    /** It was in front and has left the display. */
    private FrontApp left;
    private long leftMs;
    /** It was in front, and the phone's own screen shows it now. */
    private FrontApp away;
    /** Android's own launcher came to the front, and Mirror Home was asked to take its place. */
    private boolean hidesLauncher;
    /** The Mac sent this task to the phone, so its going there is no news. */
    private long given;

    SessionScreen(AppScreen screen, AppTasks tasks, Executor worker, Timers timers, Consumer<List<LinkMessage>> send,
            Listener listener) {
        this.timers = timers;
        this.screen = screen;
        this.tasks = tasks;
        this.worker = worker;
        this.send = send;
        this.listener = listener;
        back = new SessionBack(screen, this::run, this::answer);
    }

    /** The display exists. */
    void open(int id) {
        displayId = id;
        back.open(id);
        run("No news about apps", () -> stopWatching = screen.watch(this::look, this::opened));
        run("No news about fingerprints", () -> stopConfirm = screen.watchConfirm(this::confirms));
        look();
    }

    /** Another connection drives the session, and its Mac knows nothing yet. */
    void resume() {
        back.cancel();
        run("No resume", () -> {
            sent = null;
            depth = null;
            if (away != null) tellAway();
            if (asks) answer(new ConfirmOnPhone(true));
        });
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

    /**
     * Just before a task comes from the phone's own screen, on the worker that moves it. Without this the app shows
     * first as on the phone, and then moves down to make room for the bars.
     */
    void expect(int task) {
        if (ended || bars[0] + bars[1] == 0) return;
        guarded("No space for bars before the move", () -> screen.reserve(task, bars[0], bars[1]));
        // Not sure yet: Android knows no place of an app that has ended. The next look gives it again, or takes it
        // back when the task did not come.
        reserved.put(task, UNSURE);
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
                given = task;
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
        lookLater(LATER_MS.length);
        worker.execute(() -> {
            guarded("A swipe back stays", back::undo);
            guarded("Still watching", stopWatching::run);
            stopWatching = () -> {};
            guarded("Still hearing about fingerprints", stopConfirm::run);
            stopConfirm = () -> {};
            for (int task : reserved.keySet()) guarded("An app keeps space for bars", () -> screen.reserve(task, 0, 0));
            reserved.clear();
        });
    }

    /** Something changed, here or on another display. */
    private void look() {
        lookLater(0);
        lookOnce();
    }

    /** Replaces the looks that were planned. After the last number there are no more until the next event. */
    private synchronized void lookLater(int number) {
        if (later != null) later.cancel();
        later = ended || displayId < 0 || number == LATER_MS.length ? null : timers.after(LATER_MS[number], () -> {
            lookLater(number + 1);
            lookOnce();
        });
    }

    private void lookOnce() {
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
            guarded("No look at the phone's own screen", this::followToPhone);
            tellFront();
        });
    }

    /**
     * Somebody opened an app that was open already. A tap on a notification or on the phone's media player
     * brings it to the front where it is, so here. It belongs to the device that was touched.
     */
    private void opened(int task) {
        run("An app stays here", () -> {
            if (!listener.isPhoneUsed() || !screen.tasks(displayId).contains(task)) return;
            if (reserved.remove(task) != null) screen.reserve(task, 0, 0);
            screen.openOnPhone(task);
            look();
        });
    }

    /** Android does not say which app asks. With the phone in use, it is most likely the one there. */
    private void confirms(boolean now) {
        run("No word about a fingerprint", () -> {
            boolean isOurs = now && !listener.isPhoneUsed() && sent != null && sent.task != 0;
            if (isOurs == asks) return;
            asks = isOurs;
            answer(new ConfirmOnPhone(asks));
        });
    }

    /** Android has one task for an app, so opening it on the phone takes it away from here. */
    private void followToPhone() {
        if (away != null && !screen.isOnPhone((int) away.task)) {
            away = null;
            answer(new AppOnPhone(0, "", "", NO_ICON));
        }
        if (sent != null && sent.task != 0 && sent.task != given && !screen.tasks(displayId).contains((int) sent.task)) {
            left = sent;
            leftMs = timers.nowMs();
        }
        if (left == null) return;
        if (screen.isOnPhone((int) left.task)) {
            away = left;
            left = null;
            tellAway();
            listener.movedToPhone(away.app);
        } else if (timers.nowMs() - leftMs > MOVE_MS) {
            left = null;
        }
    }

    private void tellAway() {
        answer(new AppOnPhone(away.task, away.app, away.label, tasks.icon(away.app)));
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
        if (front == AppScreen.Front.LAUNCHER) {
            // Once: if that does not help, it must not go round in circles.
            if (!hidesLauncher) screen.showHome(displayId);
            hidesLauncher = true;
            return;
        }
        if (front == null) return;
        hidesLauncher = false;
        boolean isSame = sent != null && sent.app.equals(front.packageName);
        String label = front.task == 0 ? "" : isSame ? sent.label : SessionTasks.shorten(tasks.label(front.packageName));
        // Before the news of another app: the Mac still has the last picture.
        AppDepth now = new AppDepth(front.task, Math.min(front.screens, 0xffff));
        if (front.task != 0 && !now.equals(depth)) answer(now);
        depth = now;
        FrontApp message = new FrontApp(front.task, front.packageName, label, front.hidesTop, front.hidesBottom);
        if (message.equals(sent)) return;
        sent = message;
        if (front.task != given) given = 0;
        answer(message);
        if (!isSame) listener.front(message.app);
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

    static TaskOutcome outcome(RuntimeException e) {
        return e instanceof UnsupportedOperationException ? TaskOutcome.NOT_SUPPORTED : TaskOutcome.FAILED;
    }
}
