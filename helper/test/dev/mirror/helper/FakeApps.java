package dev.mirror.helper;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/** Stand-in for AndroidApps in unit tests. */
final class FakeApps implements AppCatalog {
    List<Entry> entries = new ArrayList<>();
    Map<String, Icon> icons = new HashMap<>();
    List<String> launched = new ArrayList<>();
    List<String> uninstalled = new ArrayList<>();
    RuntimeException listError;
    RuntimeException launchError;
    Runnable onChange;
    boolean watchStopped;

    @Override
    public List<Entry> list() {
        if (listError != null) throw listError;
        return new ArrayList<>(entries);
    }

    @Override
    public int iconCorner() {
        return 500;
    }

    @Override
    public Icon icon(String component, int profile) {
        return icons.getOrDefault(profile + ":" + component, Icon.EMPTY);
    }

    @Override
    public void launch(int displayId, String component, int profile) {
        if (launchError != null) throw launchError;
        launched.add(displayId + ":" + profile + ":" + component);
    }

    @Override
    public boolean canUninstall(String component, int profile) {
        return !component.startsWith("com.android.");
    }

    @Override
    public void uninstall(String component, int profile) {
        if (!canUninstall(component, profile)) throw new IllegalStateException("part of the system");
        uninstalled.add(profile + ":" + component);
    }

    @Override
    public Runnable watch(Runnable changed) {
        onChange = changed;
        return () -> watchStopped = true;
    }
}
