package dev.mirror.helper;

import dev.mirror.link.LinkMessages.BackGesture;
import java.util.ArrayList;
import java.util.List;
import java.util.function.Consumer;
import java.util.function.IntConsumer;

/** Displays that show what a test says. Writes down each change. */
final class FakeScreen implements AppScreen {
    final List<String> calls = new ArrayList<>();
    /** What the session's display shows. */
    Front front = Front.HOME;
    /** The tasks on the session's display. */
    List<Integer> tasks = new ArrayList<>();
    boolean hidden;
    /** Back leads to another screen of the app. */
    boolean previous;
    /** What the phone's own screen shows. */
    int onPhone;
    /** Thrown by every change when set. */
    RuntimeException problem;
    Runnable changed;
    IntConsumer opened;
    Consumer<Boolean> asks;

    private void call(String line) {
        if (problem != null) throw problem;
        calls.add(line);
    }

    @Override
    public Front front(int displayId) {
        return front;
    }

    @Override
    public void showHome(int displayId) {
        call("home " + displayId);
    }

    @Override
    public List<Integer> tasks(int displayId) {
        return new ArrayList<>(tasks);
    }

    @Override
    public void reserve(int task, int top, int bottom) {
        call("reserve " + task + " " + top + " " + bottom);
    }

    @Override
    public boolean isHidden(int task) {
        call("hidden? " + task);
        return hidden;
    }

    @Override
    public boolean isOnPhone(int task) {
        return onPhone == task;
    }

    @Override
    public void openOnPhone(int task) {
        call("phone " + task);
        onPhone = task;
        tasks.remove(Integer.valueOf(task));
    }

    @Override
    public void goBack(int displayId) {
        call("back " + displayId);
    }

    @Override
    public Back startBack(int displayId, BackGesture first) {
        call("swipe " + displayId + " " + first.progress);
        return new Back() {
            @Override
            public boolean showsPrevious() {
                return previous;
            }

            @Override
            public void move(BackGesture step) {
                call("move " + step.progress);
            }

            @Override
            public void commit() {
                call("commit");
            }

            @Override
            public void cancel() {
                call("cancel");
            }
        };
    }

    @Override
    public Runnable watchConfirm(Consumer<Boolean> onAsk) {
        asks = onAsk;
        return () -> asks = null;
    }

    @Override
    public Runnable watch(Runnable onChange, IntConsumer onOpened) {
        opened = onOpened;
        changed = onChange;
        return () -> changed = null;
    }
}
