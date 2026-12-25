package dev.mirror.helper;

/** What a session needs from Android. Tests give parts that need no phone. */
final class PhoneParts {
    final HomeScreen home;
    final AppTasks tasks;
    final AppScreen screen;
    final PhoneData data;

    PhoneParts(HomeScreen home, AppTasks tasks, AppScreen screen, PhoneData data) {
        this.home = home;
        this.tasks = tasks;
        this.screen = screen;
        this.data = data;
    }
}
