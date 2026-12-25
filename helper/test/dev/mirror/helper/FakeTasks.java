package dev.mirror.helper;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

/** Android's tasks on several displays. Writes down each change and each picture. */
final class FakeTasks implements AppTasks {
    private final Map<Integer, List<App>> displays = new HashMap<>();
    private final List<App> phone = new ArrayList<>();
    final List<String> calls = new ArrayList<>();
    /** Tasks with a real picture. */
    final Set<Integer> pictured = new HashSet<>();
    /** Apps that block screenshots. */
    final Set<Integer> blocked = new HashSet<>();
    /** Thrown by every call when set. */
    RuntimeException problem;
    /** Thrown by every call for a task when set. */
    Error error;
    /** Thrown for this task alone. */
    int refused = -1;

    synchronized void open(int display, int task, String packageName, boolean visible) {
        displays.computeIfAbsent(display, key -> new ArrayList<>()).add(new App(task, packageName, visible, 0));
    }

    synchronized void openOnPhone(int task, String packageName, long used) {
        phone.add(new App(task, packageName, false, used));
    }

    synchronized void clear(int display) {
        displays.remove(display);
    }

    private synchronized void call(String line, int task) {
        check(task);
        calls.add(line + " " + task);
    }

    private void check(int task) {
        if (problem != null) throw problem;
        if (task != 0 && error != null) throw error;
        if (task == refused) throw new IllegalStateException("Android refuses.");
    }

    @Override
    public synchronized List<App> on(int displayId) {
        check(0);
        return new ArrayList<>(displays.getOrDefault(displayId, List.of()));
    }

    @Override
    public synchronized List<App> onPhone() {
        check(0);
        return new ArrayList<>(phone);
    }

    @Override
    public void bringHere(int task, int displayId) {
        call("here " + displayId, task);
    }

    @Override
    public String label(String packageName) {
        return "Label of " + packageName;
    }

    @Override
    public byte[] icon(String packageName) {
        return new byte[] {7};
    }

    @Override
    public void takePicture(int task) {
        call("take", task);
        if (!blocked.contains(task)) pictured.add(task);
    }

    @Override
    public boolean hasPicture(int task) {
        return pictured.contains(task);
    }

    @Override
    public SmallPicture picture(int task) {
        call("read", task);
        return hasPicture(task) ? SmallPicture.of(1080, 2340, (width, height, quality) -> new byte[] {1, 2}) : null;
    }

    @Override
    public void bringToFront(int task) {
        call("front", task);
    }

    @Override
    public void end(int task) {
        call("end", task);
    }

    @Override
    public void sendToPhone(int task, int displayId) {
        call("phone", task);
    }
}
