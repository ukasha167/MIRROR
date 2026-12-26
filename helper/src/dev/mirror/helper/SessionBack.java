package dev.mirror.helper;

import dev.mirror.link.LinkMessage;
import dev.mirror.link.LinkMessages.BackGesture;
import dev.mirror.link.LinkMessages.BackResult;
import dev.mirror.link.LinkMessages.BackTarget;
import dev.mirror.link.LinkMessages.TaskOutcome;
import java.util.concurrent.atomic.AtomicReference;
import java.util.function.BiConsumer;
import java.util.function.Consumer;

/**
 * One session's swipe back from an edge of the window. The app in front hears of each step, so that it can show its
 * previous screen.
 *
 * Calls return at once. The work runs on the session's worker, in order, and only there open and problem are used.
 */
final class SessionBack {
    private final AppScreen screen;
    private final BiConsumer<String, SessionScreen.Work> run;
    private final Consumer<LinkMessage> answer;
    /** The newest step that waits for the worker. The ones before it are out of date. */
    private final AtomicReference<BackGesture> next = new AtomicReference<>();
    private volatile int displayId = -1;
    private AppScreen.Back open;
    /** Why the swipe did not start. */
    private RuntimeException problem;

    /** run gets what to write when the work fails, and the work. */
    SessionBack(AppScreen screen, BiConsumer<String, SessionScreen.Work> run, Consumer<LinkMessage> answer) {
        this.screen = screen;
        this.run = run;
        this.answer = answer;
    }

    void open(int id) {
        displayId = id;
    }

    void swipe(BackGesture step) {
        if (displayId < 0) return;
        switch (step.action) {
            case BEGIN:
                run.accept("No swipe back", () -> begin(step));
                break;
            case MOVE:
                if (next.getAndSet(step) == null) run.accept("No step of a swipe back", this::move);
                break;
            case END:
                run.accept("No end of a swipe back", () -> finish(step));
                break;
            default:
                cancel();
        }
    }

    /** The Mac took it back, or its connection is gone. */
    void cancel() {
        run.accept("A swipe back stays", this::undo);
    }

    private void begin(BackGesture step) {
        try {
            undo();
            open = screen.startBack(displayId, step);
            AppScreen.Front front = screen.front(displayId);
            answer.accept(new BackTarget(front == null ? 0 : front.task, open.showsPrevious()));
        } catch (RuntimeException e) {
            // The Mac hears it at the end: until then the user may change their mind.
            problem = e;
            answer.accept(new BackTarget(0, false));
            Trace.log("A swipe back did not start", e);
        }
    }

    private void move() {
        BackGesture step = next.getAndSet(null);
        if (open != null) open.move(step);
    }

    private void finish(BackGesture step) {
        try {
            if (problem != null) throw problem;
            // It began on a connection that is gone.
            if (open == null) open = screen.startBack(displayId, step);
            open.commit();
            answer.accept(new BackResult(TaskOutcome.DONE, ""));
        } catch (RuntimeException e) {
            answer.accept(new BackResult(SessionScreen.outcome(e), SessionTasks.detail(e)));
        } finally {
            open = null;
            problem = null;
        }
    }

    /** The same, on the worker. */
    void undo() {
        AppScreen.Back old = open;
        open = null;
        problem = null;
        if (old != null) old.cancel();
    }
}
