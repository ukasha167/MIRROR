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
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.drawable.AdaptiveIconDrawable;
import android.graphics.drawable.Drawable;
import android.os.UserHandle;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import java.util.zip.CRC32;

/**
 * Lists installed launchable apps, renders icons with start colours, and starts apps on a virtual
 * display as the shell user. Private Space profiles are never included.
 */
final class AndroidApps implements AppCatalog {
    private static final int ICON_LARGE = 128;
    private static final int ICON_SMALL = 96;
    private static final int MAX_ICON_BYTES = 48 * 1024;
    private static final long WATCH_MS = 10_000;
    private static final String PRIVATE_PROFILE = "android.os.usertype.profile.PRIVATE";
    /** FLAG_ACTIVITY_NEW_TASK | FLAG_ACTIVITY_RESET_TASK_IF_NEEDED, matching Android's launcher. */
    private static final String LAUNCH_FLAGS = "0x10200000";

    private final SystemCommand command;
    private final Timers timers;
    private Context context;
    private PackageManager packages;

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
                long hash = iconHash(pm, activity, userId);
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
            Drawable raw = activity.loadIcon(pm);
            if (raw == null) return Icon.EMPTY;
            long startColor = extractStartColor(raw);
            Drawable badged = badge(pm, raw, profile);
            byte[] png = encodeIcon(badged, ICON_LARGE);
            if (png.length == 0) png = encodeIcon(badged, ICON_SMALL);
            return new Icon(png, startColor);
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
    public Runnable watch(Runnable changed) {
        PackageManager pm = packages();
        if (pm == null) return () -> {};
        final int[] sequence = {currentSequence(pm)};
        final int[] count = {safeCount()};
        final Timers.Timer[] timer = new Timers.Timer[1];
        final boolean[] stopped = {false};
        Runnable[] tick = new Runnable[1];
        tick[0] = () -> {
            if (stopped[0]) return;
            try {
                boolean updated = false;
                ChangedPackages diff = pm.getChangedPackages(sequence[0]);
                if (diff != null) {
                    sequence[0] = diff.getSequenceNumber();
                    updated = true;
                }
                int now = safeCount();
                if (now >= 0 && now != count[0]) {
                    count[0] = now;
                    updated = true;
                }
                if (updated) changed.run();
            } catch (RuntimeException e) {
                Trace.log("App change check failed", e);
            }
            if (!stopped[0]) timer[0] = timers.after(WATCH_MS, tick[0]);
        };
        timer[0] = timers.after(WATCH_MS, tick[0]);
        return () -> {
            stopped[0] = true;
            if (timer[0] != null) timer[0].cancel();
        };
    }

    private int safeCount() {
        try {
            return list().size();
        } catch (RuntimeException e) {
            return -1;
        }
    }

    private static int currentSequence(PackageManager pm) {
        try {
            ChangedPackages changed = pm.getChangedPackages(0);
            return changed == null ? 0 : changed.getSequenceNumber();
        } catch (RuntimeException e) {
            return 0;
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

    private static Drawable badge(PackageManager pm, Drawable icon, int profile) {
        if (profile == 0) return icon;
        try {
            UserHandle handle = (UserHandle) Hidden.callStatic("android.os.UserHandle", "of",
                new Class<?>[] {int.class}, profile);
            Drawable badged = pm.getUserBadgedIcon(icon, handle);
            return badged == null ? icon : badged;
        } catch (RuntimeException e) {
            return icon;
        }
    }

    private static byte[] encodeIcon(Drawable icon, int pixels) {
        Bitmap bitmap = Bitmap.createBitmap(pixels, pixels, Bitmap.Config.ARGB_8888);
        try {
            icon.setBounds(0, 0, pixels, pixels);
            icon.draw(new Canvas(bitmap));
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            if (!bitmap.compress(Bitmap.CompressFormat.PNG, 100, out)) return new byte[0];
            return out.size() <= MAX_ICON_BYTES ? out.toByteArray() : new byte[0];
        } finally {
            bitmap.recycle();
        }
    }

    /** Samples an opaque background colour for the app's launch card before the first video frame. */
    private static long extractStartColor(Drawable drawable) {
        Drawable source = drawable instanceof AdaptiveIconDrawable
            ? ((AdaptiveIconDrawable) drawable).getBackground()
            : drawable;
        if (source == null) source = drawable;
        Bitmap small = Bitmap.createBitmap(16, 16, Bitmap.Config.ARGB_8888);
        try {
            source.setBounds(0, 0, 16, 16);
            source.draw(new Canvas(small));
            long r = 0, g = 0, b = 0;
            int count = 0;
            int[] coords = {2, 13};
            for (int y : coords) {
                for (int x : coords) {
                    int px = small.getPixel(x, y);
                    if (Color.alpha(px) < 200) continue;
                    r += Color.red(px);
                    g += Color.green(px);
                    b += Color.blue(px);
                    count++;
                }
            }
            if (count == 0) {
                int center = small.getPixel(8, 8);
                if (Color.alpha(center) < 128) return 0;
                return (0xFF000000L | (center & 0x00FFFFFFL));
            }
            return 0xFF000000L | ((r / count) << 16) | ((g / count) << 8) | (b / count);
        } catch (RuntimeException e) {
            return 0;
        } finally {
            small.recycle();
        }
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

    private static long iconHash(PackageManager pm, ActivityInfo activity, int userId) {
        long updated = 0;
        try {
            PackageInfo pkg = pm.getPackageInfo(activity.packageName, 0);
            updated = pkg.lastUpdateTime;
        } catch (PackageManager.NameNotFoundException | RuntimeException ignored) {}
        CRC32 crc = new CRC32();
        crc.update((activity.packageName + "/" + activity.name + ":" + userId + ":"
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
