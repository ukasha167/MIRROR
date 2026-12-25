package dev.mirror.helper;

import java.util.ArrayList;
import java.util.List;

/** Displays that show what a test says. Writes down each change. */
final class FakeScreen implements AppScreen {
    final List<String> calls = new ArrayList<>();
    /** What the session's display shows. */
    Front front = Front.HOME;
    /** The tasks on the session's display. */
    List<Integer> tasks = new ArrayList<>();
    boolean hidden;
    /** Thrown by every change when set. */
    RuntimeException problem;
    Runnable changed;

    private void call(String line) {
        if (problem != null) throw problem;
        calls.add(line);
    }

    @Override
    public Front front(int displayId) {
        return front;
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
    public void openOnPhone(int task) {
        call("phone " + task);
        tasks.remove(Integer.valueOf(task));
    }

    @Override
    public void goBack(int displayId) {
        call("back " + displayId);
    }

    @Override
    public Runnable watch(Runnable onChange) {
        changed = onChange;
        return () -> changed = null;
    }
}
