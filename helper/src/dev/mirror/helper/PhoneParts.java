package dev.mirror.helper;

/** What a session needs from Android. Tests give parts that need no phone. */
final class PhoneParts {
    final HomeScreen home;
    final AppTasks tasks;
    final AppScreen screen;
    final PhoneData data;
    final PhoneSound sound;
    final AppCatalog apps;
    final SharedKeyboard keyboard;
    /** True when a session may have a hardware keyboard of its own. */
    final boolean hardKeys;
    final Share share;
    final PhoneControls controls;
    final Continuity continuity;
    final MacPage page;

    PhoneParts(HomeScreen home, AppTasks tasks, AppScreen screen, PhoneData data, PhoneSound sound) {
        this(home, tasks, screen, data, sound, new AppCatalog() {
            @Override public java.util.List<Entry> list() { throw new UnsupportedOperationException("No app catalog."); }
            @Override public int iconCorner() { return 0; }
            @Override public Icon icon(String component, int profile) { return Icon.EMPTY; }
            @Override public void launch(int displayId, String component, int profile) {
                throw new UnsupportedOperationException("No app catalog.");
            }
            @Override public boolean canUninstall(String component, int profile) { return false; }
            @Override public void uninstall(String component, int profile) {
                throw new UnsupportedOperationException("No app catalog.");
            }
            @Override public Runnable watch(Runnable changed) { return () -> {}; }
        });
    }

    PhoneParts(HomeScreen home, AppTasks tasks, AppScreen screen, PhoneData data, PhoneSound sound, AppCatalog apps) {
        this(home, tasks, screen, data, sound, apps, SharedKeyboard.none(), false, Share.none());
    }

    PhoneParts(HomeScreen home, AppTasks tasks, AppScreen screen, PhoneData data, PhoneSound sound, AppCatalog apps,
            SharedKeyboard keyboard, boolean hardKeys) {
        this(home, tasks, screen, data, sound, apps, keyboard, hardKeys, Share.none());
    }

    PhoneParts(HomeScreen home, AppTasks tasks, AppScreen screen, PhoneData data, PhoneSound sound, AppCatalog apps,
            SharedKeyboard keyboard, boolean hardKeys, Share share) {
        this(home, tasks, screen, data, sound, apps, keyboard, hardKeys, share, PhoneControls.none());
    }

    PhoneParts(HomeScreen home, AppTasks tasks, AppScreen screen, PhoneData data, PhoneSound sound, AppCatalog apps,
            SharedKeyboard keyboard, boolean hardKeys, Share share, PhoneControls controls) {
        this(home, tasks, screen, data, sound, apps, keyboard, hardKeys, share, controls, Continuity.none());
    }

    PhoneParts(HomeScreen home, AppTasks tasks, AppScreen screen, PhoneData data, PhoneSound sound, AppCatalog apps,
            SharedKeyboard keyboard, boolean hardKeys, Share share, PhoneControls controls, Continuity continuity) {
        this(home, tasks, screen, data, sound, apps, keyboard, hardKeys, share, controls, continuity, MacPage.none());
    }

    PhoneParts(HomeScreen home, AppTasks tasks, AppScreen screen, PhoneData data, PhoneSound sound, AppCatalog apps,
            SharedKeyboard keyboard, boolean hardKeys, Share share, PhoneControls controls, Continuity continuity, MacPage page) {
        this.home = home;
        this.tasks = tasks;
        this.screen = screen;
        this.data = data;
        this.sound = sound;
        this.apps = apps;
        this.keyboard = keyboard;
        this.hardKeys = hardKeys;
        this.share = share;
        this.controls = controls;
        this.continuity = continuity;
        this.page = page;
    }
}
