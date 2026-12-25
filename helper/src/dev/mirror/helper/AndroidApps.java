package dev.mirror.helper;

import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ActivityInfo;
import android.content.pm.ApplicationInfo;
import android.content.pm.ChangedPackages;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.content.pm.ResolveInfo;
import android.content.res.Configuration;
import android.graphics.drawable.Drawable;
import java.io.IOException;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import java.util.zip.CRC32;

/**
 * Lists the apps that a launcher shows, draws their icons, and starts them on a virtual display as the
 * shell user. Private Space profiles are never included.
 */
final class AndroidApps implements AppCatalog {
    /** Pixels, best first. A picture that is small enough holds up pings for a few ms at most. */
    private static final int[] ICON_SIZES = {144, 112, 80};
    private static final int MAX_ICON_BYTES = 64 * 1024;
    /** One update of an app sends several pieces of news. */
    private static final long REST_MS = 700;
    /** For an Android version without news about apps. */
    private static final long WATCH_MS = 60_000;
    private static final String PRIVATE_PROFILE = "android.os.usertype.profile.PRIVATE";
    /**
     * As Android's launcher: FLAG_ACTIVITY_NEW_TASK and FLAG_ACTIVITY_RESET_TASK_IF_NEEDED. And
     * FLAG_ACTIVITY_NO_ANIMATION, because the Mac animates the app itself.
     */
    private static final String LAUNCH_FLAGS = "0x10210000";
    /** A large app takes some seconds. */
    private static final long UNINSTALL_MS = 30_000;
    /** Goes into each hash, so that the Mac asks again for icons and start colours that an older helper read. */
    private static final String DRAWN_AS = "square-3";

    private final SystemCommand command;
    private final Timers timers;
    private Context context;
    private PackageManager packages;
    /** Below 0: not read yet. */
    private int corner = -1;

    AndroidApps(SystemCommand command, Timers timers) {
        this.command = command;
        this.timers = timers;
    }

    @Override
    public List<Entry> list() {
        PackageManager pm = packages();
        if (pm == null) throw new UnsupportedOperationException("Android gave no PackageManager.");
        List<Entry> entries = new ArrayList<>();
        Set<String> seen = new HashSet<>();
        boolean dark = isDark();
        for (int userId : allowedProfiles()) {
            Intent query = new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER);
            List<ResolveInfo> resolved = queryActivities(pm, query, userId);
            for (ResolveInfo info : resolved) {
                ActivityInfo activity = info.activityInfo;
                if (activity == null || activity.packageName == null || activity.name == null) continue;
                String component = activity.packageName + "/" + activity.name;
                if (HomeLauncher.COMPONENT.equals(component)) continue;
                String key = userId + ":" + component;
                if (!seen.add(key)) continue;
                String label = safeLabel(info, pm, activity.packageName);
                boolean paused = activity.applicationInfo != null
                    && (activity.applicationInfo.flags & ApplicationInfo.FLAG_SUSPENDED) != 0;
                long hash = iconHash(pm, activity, userId, dark);
                entries.add(new Entry(component, userId, label, hash, paused, userId != 0));
            }
        }
        return entries;
    }

    @Override
    public Icon icon(String component, int profile) {
        if (!AppCatalog.isValidComponent(component) || !AppCatalog.isValidProfile(profile)) return Icon.EMPTY;
        PackageManager pm = packages();
        if (pm == null) return Icon.EMPTY;
        ComponentName name = ComponentName.unflattenFromString(component);
        if (name == null) return Icon.EMPTY;
        try {
            ActivityInfo activity = resolveActivity(pm, name, profile);
            if (activity == null) return Icon.EMPTY;
            Drawable icon = activity.loadIcon(pm);
            if (icon == null) return Icon.EMPTY;
            byte[] png = new byte[0];
            for (int size : ICON_SIZES) {
                if (png.length == 0) png = IconArt.square(icon, size, MAX_ICON_BYTES);
            }
            return new Icon(png, StartScreen.colour(context, activity, isDark()));
        } catch (RuntimeException | OutOfMemoryError | StackOverflowError e) {
            return Icon.EMPTY;
        }
    }

    @Override
    public void launch(int displayId, String component, int profile) {
        if (!AppCatalog.isValidComponent(component)) {
            throw new IllegalArgumentException("Invalid component: " + component);
        }
        if (!AppCatalog.isValidProfile(profile)) {
            throw new IllegalArgumentException("Invalid profile: " + profile);
        }
        try {
            String output = command.run("/system/bin/cmd", "activity", "start-activity",
                "--display", Integer.toString(displayId),
                "--user", Integer.toString(profile),
                "-a", "android.intent.action.MAIN",
                "-c", "android.intent.category.LAUNCHER",
                "-f", LAUNCH_FLAGS,
                "-n", component);
            for (String line : output.split("\n")) {
                String text = line.trim();
                if (text.startsWith("Error") || text.contains("Exception")) {
                    throw new IllegalStateException(ControlConnection.shorten(text));
                }
            }
        } catch (IOException e) {
            throw new IllegalStateException("The start command failed: " + e.getMessage());
        }
    }

    @Override
    public boolean canUninstall(String component, int profile) {
        ComponentName name = AppCatalog.isValidComponent(component) ? ComponentName.unflattenFromString(component) : null;
        PackageManager pm = packages();
        if (name == null || pm == null || !AppCatalog.isValidProfile(profile)) return false;
        ActivityInfo activity = resolveActivity(pm, name, profile);
        return activity != null && activity.applicationInfo != null
            && (activity.applicationInfo.flags & (ApplicationInfo.FLAG_SYSTEM | ApplicationInfo.FLAG_UPDATED_SYSTEM_APP)) == 0;
    }

    @Override
    public void uninstall(String component, int profile) {
        if (!canUninstall(component, profile)) throw new IllegalStateException("This app cannot be uninstalled.");
        try {
            String output = command.run(UNINSTALL_MS, "/system/bin/cmd", "package", "uninstall",
                "--user", Integer.toString(profile), component.substring(0, component.indexOf('/')));
            if (!output.trim().startsWith("Success")) throw new IllegalStateException(ControlConnection.shorten(output.trim()));
        } catch (IOException e) {
            throw new IllegalStateException("The uninstall command failed: " + e.getMessage());
        }
    }

    @Override
    public synchronized int iconCorner() {
        if (corner < 0) corner = IconArt.corner(command);
        return corner;
    }

    /** Android tells about each app that comes, goes or changes. */
    @Override
    public Runnable watch(Runnable changed) {
        try {
            Object service = AndroidService.find("package", "android.content.pm.IPackageManager");
            Class<?> type = Hidden.type("android.os.IRemoteCallback");
            Rest rest = new Rest(changed);
            Object listener = AndroidEvents.listener("android.os.IRemoteCallback", rest::news);
            Hidden.call(service, "registerPackageMonitorCallback", new Class<?>[] {type, int.class}, listener, 0);
            return () -> {
                rest.stop();
                Hidden.call(service, "unregisterPackageMonitorCallback", new Class<?>[] {type}, listener);
            };
        } catch (RuntimeException e) {
            Trace.log("No news about apps, so Mirror looks once a minute", e);
            return look(changed);
        }
    }

    /** Waits until the news stop, and then tells once. */
    private final class Rest {
        private final Runnable changed;
        private Timers.Timer timer;
        private boolean stopped;

        Rest(Runnable changed) {
            this.changed = changed;
        }

        synchronized void news() {
            if (timer != null) timer.cancel();
            if (!stopped) timer = timers.after(REST_MS, changed);
        }

        synchronized void stop() {
            stopped = true;
            if (timer != null) timer.cancel();
        }
    }

    private Runnable look(Runnable changed) {
        PackageManager pm = packages();
        if (pm == null) return () -> {};
        int[] sequence = {currentSequence(pm)};
        boolean[] stopped = {false};
        Runnable[] tick = new Runnable[1];
        tick[0] = () -> {
            if (stopped[0]) return;
            try {
                ChangedPackages news = pm.getChangedPackages(sequence[0]);
                if (news != null) {
                    sequence[0] = news.getSequenceNumber();
                    changed.run();
                }
            } catch (RuntimeException e) {
                Trace.log("App change check failed", e);
            }
            timers.after(WATCH_MS, tick[0]);
        };
        timers.after(WATCH_MS, tick[0]);
        return () -> stopped[0] = true;
    }

    private static int currentSequence(PackageManager pm) {
        try {
            ChangedPackages changed = pm.getChangedPackages(0);
            return changed == null ? 0 : changed.getSequenceNumber();
        } catch (RuntimeException e) {
            return 0;
        }
    }

    /** The phone's dark mode. The Context of a program without an app does not know it. */
    private static boolean isDark() {
        try {
            Object service = AndroidService.find("activity", "android.app.IActivityManager");
            Configuration now = (Configuration) Hidden.call(service, "getConfiguration");
            return (now.uiMode & Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES;
        } catch (RuntimeException e) {
            return false;
        }
    }

    /** Owner (0) plus non-private profiles (work, clone). Falls back to owner only. */
    private static List<Integer> allowedProfiles() {
        List<Integer> ids = new ArrayList<>();
        try {
            Object service = AndroidService.find("user", "android.os.IUserManager");
            List<?> users = (List<?>) Hidden.call(service, "getUsers",
                new Class<?>[] {boolean.class, boolean.class, boolean.class}, true, true, true);
            if (users != null) {
                for (Object user : users) {
                    int id = (int) Hidden.field(user, "id");
                    if (id < 0 || isPrivateProfile(user)) continue;
                    ids.add(id);
                }
            }
        } catch (RuntimeException e) {
            Trace.log("No profile list, using owner only", e);
        }
        if (ids.isEmpty()) ids.add(0);
        return ids;
    }

    private static boolean isPrivateProfile(Object userInfo) {
        try {
            Object type = Hidden.field(userInfo, "userType");
            if (PRIVATE_PROFILE.equals(type)) return true;
        } catch (RuntimeException ignored) {}
        try {
            Object flag = Hidden.call(userInfo, "isPrivateProfile");
            if (Boolean.TRUE.equals(flag)) return true;
        } catch (RuntimeException ignored) {}
        return false;
    }

    @SuppressWarnings("unchecked")
    private static List<ResolveInfo> queryActivities(PackageManager pm, Intent intent, int userId) {
        try {
            return (List<ResolveInfo>) Hidden.call(pm, "queryIntentActivitiesAsUser",
                new Class<?>[] {Intent.class, int.class, int.class}, intent, 0, userId);
        } catch (RuntimeException e) {
            return userId == 0 ? pm.queryIntentActivities(intent, 0) : List.of();
        }
    }

    private static ActivityInfo resolveActivity(PackageManager pm, ComponentName component, int profile) {
        Intent intent = new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER).setComponent(component);
        for (ResolveInfo info : queryActivities(pm, intent, profile)) {
            if (info.activityInfo != null) return info.activityInfo;
        }
        if (profile == 0) {
            try {
                return pm.getActivityInfo(component, 0);
            } catch (PackageManager.NameNotFoundException ignored) {}
        }
        return null;
    }

    private static String safeLabel(ResolveInfo info, PackageManager pm, String fallback) {
        try {
            CharSequence raw = info.loadLabel(pm);
            String text = raw == null ? "" : raw.toString().trim();
            return text.isEmpty() ? fallback : text;
        } catch (RuntimeException e) {
            return fallback;
        }
    }

    private static long iconHash(PackageManager pm, ActivityInfo activity, int userId, boolean dark) {
        long updated = 0;
        try {
            PackageInfo pkg = pm.getPackageInfo(activity.packageName, 0);
            updated = pkg.lastUpdateTime;
        } catch (PackageManager.NameNotFoundException | RuntimeException ignored) {}
        CRC32 crc = new CRC32();
        crc.update((DRAWN_AS + ":" + dark + ":" + activity.packageName + "/" + activity.name + ":" + userId + ":"
            + updated + ":" + activity.icon + ":" + (activity.applicationInfo == null ? 0 : activity.applicationInfo.icon)).getBytes());
        return crc.getValue() == 0 ? 1L : crc.getValue();
    }

    private synchronized PackageManager packages() {
        if (packages != null) return packages;
        try {
            if (context == null) context = AppLooks.systemContext();
            packages = context.getPackageManager();
        } catch (ReflectiveOperationException | RuntimeException e) {
            Trace.log("No PackageManager for app list", e);
        }
        return packages;
    }
}
