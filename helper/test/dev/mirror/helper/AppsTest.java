package dev.mirror.helper;

import dev.mirror.link.LinkMessages.AppEntry;
import dev.mirror.link.LinkMessages.AppIcon;
import dev.mirror.link.LinkMessages.AppList;
import dev.mirror.link.LinkMessages.AppsChanged;
import dev.mirror.link.LinkMessages.CheckUninstall;
import dev.mirror.link.LinkMessages.GetAppIcon;
import dev.mirror.link.LinkMessages.LaunchApp;
import dev.mirror.link.LinkMessages.LaunchResult;
import dev.mirror.link.LinkMessages.TaskOutcome;
import dev.mirror.link.LinkMessages.UninstallApp;
import dev.mirror.link.LinkMessages.UninstallResult;
import java.util.List;
import java.util.stream.Collectors;

/** Tests SessionApps, component validation, icon delivery, launch, and change notifications. */
public final class AppsTest {
    private static SessionApps make(FakeApps apps, FakeLink link, int[] covered) {
        return new SessionApps(apps, new TaskWorkers(Runnable::run, Runnable::run),
            next -> {
                covered[0]++;
                next.run();
            },
            messages -> messages.forEach(link::send));
    }

    public static void componentValidationRejectsUnsafeInput() {
        Check.isTrue(AppCatalog.isValidComponent("com.example.app/.MainActivity"), "valid short class");
        Check.isTrue(AppCatalog.isValidComponent("com.example.app/com.example.app.Main$Sub"), "valid inner class");
        Check.isTrue(!AppCatalog.isValidComponent("com.example.app"), "missing slash");
        Check.isTrue(!AppCatalog.isValidComponent("com.example.app/"), "empty class");
        Check.isTrue(!AppCatalog.isValidComponent("/Main"), "empty package");
        Check.isTrue(!AppCatalog.isValidComponent("com.example.app/a/b"), "extra slash");
        Check.isTrue(!AppCatalog.isValidComponent("com.example.app/;rm -rf /"), "shell chars");
        Check.isTrue(!AppCatalog.isValidComponent("bad/Main"), "invalid package");
        Check.isTrue(AppCatalog.isValidProfile(0), "owner profile");
        Check.isTrue(!AppCatalog.isValidProfile(-1), "negative profile");
        Check.isTrue(!AppCatalog.isValidProfile(100_000), "huge profile");
    }

    public static void listReturnsEntriesAndCount() {
        FakeApps fake = new FakeApps();
        fake.entries.add(new AppCatalog.Entry("com.example.a/.Main", 0, "Alpha", 111, false, false));
        fake.entries.add(new AppCatalog.Entry("com.example.b/.Main", 10, "Beta", 222, true, true));
        FakeLink link = new FakeLink();
        SessionApps session = make(fake, link, new int[1]);
        session.open(42);
        session.list(7);
        List<AppEntry> entries = link.sent.stream().filter(m -> m instanceof AppEntry)
            .map(m -> (AppEntry) m).collect(Collectors.toList());
        Check.equal(2, entries.size());
        Check.equal("com.example.a/.Main", entries.get(0).component);
        Check.equal("Beta", entries.get(1).label);
        Check.isTrue(entries.get(1).paused && entries.get(1).work, "work profile flags");
        AppList tail = link.last(AppList.class);
        Check.equal(TaskOutcome.DONE, tail.outcome);
        Check.equal(2, tail.count);
        Check.equal(7L, tail.request);
        Check.equal(500, tail.iconCorner);
    }

    public static void iconReturnsPngAndStartColorAndRejectsBadComponent() {
        FakeApps fake = new FakeApps();
        fake.icons.put("0:com.example.a/.Main", new AppCatalog.Icon(new byte[] {1, 2, 3}, 0xFF112233L));
        FakeLink link = new FakeLink();
        SessionApps session = make(fake, link, new int[1]);
        session.icon(new GetAppIcon(3, "com.example.a/.Main", 0));
        AppIcon icon = link.last(AppIcon.class);
        Check.equal(3L, icon.request);
        Check.equal(new byte[] {1, 2, 3}, icon.png);
        Check.equal(0xFF112233L, icon.startColor);

        session.icon(new GetAppIcon(4, "bad;cmd", 0));
        AppIcon rejected = link.last(AppIcon.class);
        Check.equal(0, rejected.png.length);
    }

    public static void launchCoversSnapshotAndStartsOnDisplay() {
        FakeApps fake = new FakeApps();
        FakeLink link = new FakeLink();
        int[] covered = new int[1];
        SessionApps session = make(fake, link, covered);
        session.open(55);
        session.launch(new LaunchApp(9, "com.example.a/.Main", 10));
        Check.equal(1, covered[0]);
        Check.equal(List.of("55:10:com.example.a/.Main"), fake.launched);
        LaunchResult result = link.last(LaunchResult.class);
        Check.equal(TaskOutcome.DONE, result.outcome);
        Check.equal(9L, result.request);

        session.launch(new LaunchApp(10, "invalid", 0));
        Check.equal(TaskOutcome.FAILED, link.last(LaunchResult.class).outcome);
    }

    public static void uninstallsOnlyWhatTheUserInstalledAndACheckChangesNothing() {
        FakeApps fake = new FakeApps();
        FakeLink link = new FakeLink();
        SessionApps session = make(fake, link, new int[1]);
        session.checkUninstall(new CheckUninstall(1, "com.example.a/.Main", 10));
        Check.equal(TaskOutcome.DONE, link.last(UninstallResult.class).outcome);
        session.checkUninstall(new CheckUninstall(2, "com.android.settings/.Main", 0));
        Check.equal(TaskOutcome.FAILED, link.last(UninstallResult.class).outcome);
        Check.equal(List.of(), fake.uninstalled);

        session.uninstall(new UninstallApp(3, "com.example.a/.Main", 10));
        Check.equal(3L, link.last(UninstallResult.class).request);
        Check.equal(TaskOutcome.DONE, link.last(UninstallResult.class).outcome);
        Check.equal(List.of("10:com.example.a/.Main"), fake.uninstalled);

        session.uninstall(new UninstallApp(4, "com.android.settings/.Main", 0));
        Check.equal(TaskOutcome.FAILED, link.last(UninstallResult.class).outcome);
        session.uninstall(new UninstallApp(5, "bad;cmd", 0));
        Check.equal(TaskOutcome.FAILED, link.last(UninstallResult.class).outcome);
        Check.equal(1, fake.uninstalled.size());
    }

    public static void changeWatcherNotifiesAndStopsOnEnd() {
        FakeApps fake = new FakeApps();
        FakeLink link = new FakeLink();
        SessionApps session = make(fake, link, new int[1]);
        session.open(55);
        Check.isTrue(fake.onChange != null, "watching");
        fake.onChange.run();
        Check.isTrue(link.last(AppsChanged.class) != null, "sent AppsChanged");
        session.end();
        Check.isTrue(fake.watchStopped, "stopped watching");
    }

    public static void unsupportedListReportsNotSupported() {
        FakeApps fake = new FakeApps();
        fake.listError = new UnsupportedOperationException("no pm");
        FakeLink link = new FakeLink();
        SessionApps session = make(fake, link, new int[1]);
        session.list(1);
        Check.equal(TaskOutcome.NOT_SUPPORTED, link.last(AppList.class).outcome);
    }

    public static void startColourIsTheOneWithTheMostPixels() {
        Check.equal(0, MainColour.of(new int[0]));
        // A logo in the middle of a dark page, and pixels that differ by the noise of a picture.
        Check.equal(0xFF202124, MainColour.of(new int[] {0xFF202124, 0xFFDB4437, 0xFFDB4437, 0xFF212225, 0xFF202124, 0xFF4285F4}));
    }

    public static void cornerOfTheIconShape() {
        // A shape that covers everything outside of the corners. The corner of a circle ends after 14.6%.
        Check.equal(500, IconShape.corner((x, y) -> Math.hypot(x - 0.5, y - 0.5) <= 0.5));
        Check.equal(0, IconShape.corner((x, y) -> true));
        int quarter = IconShape.corner((x, y) -> {
            double dx = Math.max(0, Math.abs(x - 0.5) - 0.25), dy = Math.max(0, Math.abs(y - 0.5) - 0.25);
            return Math.hypot(dx, dy) <= 0.25;
        });
        Check.isTrue(quarter >= 240 && quarter <= 260, "a radius of a quarter, got " + quarter);
        Check.equal(500, IconShape.corner((x, y) -> false));
    }
}
