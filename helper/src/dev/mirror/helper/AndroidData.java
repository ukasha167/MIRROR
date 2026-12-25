package dev.mirror.helper;

import android.content.res.Configuration;
import android.os.SystemClock;
import android.text.format.DateFormat;
import dev.mirror.link.LinkMessages.PhoneStatus;
import dev.mirror.link.LinkMessages.PhoneStyle;
import dev.mirror.link.LinkMessages.PhoneWallpaper;
import java.io.IOException;
import java.util.Locale;

/**
 * Reads Android's services without a Context, as the shell user. Tried on Android 17. A part that this
 * version does not tell is left out.
 */
final class AndroidData implements PhoneData {
    private static final String BATTERY = "android.os.IBatteryPropertiesRegistrar";
    private static final String PROPERTY = "android.os.BatteryProperty";
    private static final String TELEPHONY = "com.android.internal.telephony.ITelephony";
    private static final String SIM_CARDS = "com.android.internal.telephony.ISub";
    private static final String ACTIVITIES = "android.app.IActivityManager";
    private static final int CAPACITY = 4;
    private static final int STATUS = 6;
    private static final int CHARGING = 2;
    private static final int FULL = 5;
    private static final int EVERY_PROPERTY = -1;
    /** The user changes the look of the clock and the battery once in years, and a look costs a process. */
    private static final long CLOCK_MS = 10 * 60_000;

    private final SystemCommand command;
    private boolean clock24;
    private long clockRead = -CLOCK_MS;
    private boolean percent;
    private long percentRead = -CLOCK_MS;
    /** The colours belong to it. */
    private String theme = "";
    private long arrow;
    private long disc;

    AndroidData(SystemCommand command) {
        this.command = command;
    }

    private interface Number {
        int read() throws IOException;
    }

    @Override
    public synchronized PhoneStatus read() {
        int battery = number("battery", () -> StatusText.level(property(CAPACITY), 100));
        int charge = number("charging", () -> (int) property(STATUS));
        int wifi = number("Wi-Fi", () -> StatusText.wifi(command.run("/system/bin/cmd", "wifi", "status")));
        int mobile = number("mobile signal", AndroidData::mobile);
        String zone = (String) Hidden.callStatic("android.os.SystemProperties", "get", new Class<?>[] {String.class}, "persist.sys.timezone");
        return new PhoneStatus(battery, charge == CHARGING || charge == FULL, wifi, mobile, clock24(), zone);
    }

    @Override
    public synchronized PhoneStyle style() {
        try {
            Configuration now = (Configuration) Hidden.call(AndroidService.find("activity", ACTIVITIES), "getConfiguration");
            boolean isDark = (now.uiMode & Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES;
            // Android counts the changes of its colours.
            String theme = isDark + " " + Hidden.field(now, "assetsSeq");
            if (!theme.equals(this.theme)) {
                // What Android's own back arrow uses.
                arrow = colour(isDark ? "100" : "900");
                disc = colour(isDark ? "700" : "200");
                this.theme = theme;
            }
            return new PhoneStyle(Math.round(now.fontScale * 100), batteryPercent(), arrow, disc);
        } catch (IOException | RuntimeException e) {
            Trace.log("No look of the bars", e);
            return new PhoneStyle(0, false, 0, 0);
        }
    }

    private long colour(String tone) throws IOException {
        return StatusText.colour(command.run("/system/bin/cmd", "overlay", "lookup", "android", "android:color/system_accent2_" + tone));
    }

    private boolean batteryPercent() throws IOException {
        long now = SystemClock.elapsedRealtime();
        if (now - percentRead < CLOCK_MS) return percent;
        percentRead = now;
        percent = command.run("/system/bin/cmd", "settings", "get", "system", "status_bar_show_battery_percent").trim().equals("1");
        return percent;
    }

    @Override
    public PhoneWallpaper wallpaper(long known) {
        return ScreenLook.wallpaper(known);
    }

    private static int number(String what, Number number) {
        try {
            return number.read();
        } catch (IOException | RuntimeException e) {
            Trace.log("No " + what, e);
            return NONE;
        }
    }

    private static long property(int id) {
        Object value = Hidden.create(PROPERTY);
        Hidden.call(AndroidService.find("batteryproperties", BATTERY), "getProperty", new Class<?>[] {int.class, Hidden.type(PROPERTY)}, id, value);
        return (long) Hidden.call(value, "getLong");
    }

    private static int mobile() {
        // SubscriptionManager answers -1 to a program that is not an app.
        int subscription = (int) Hidden.call(AndroidService.find("isub", SIM_CARDS), "getDefaultDataSubId");
        if (subscription < 0) return NONE;
        Object signal = Hidden.call(AndroidService.find("phone", TELEPHONY), "getSignalStrength", new Class<?>[] {int.class}, subscription);
        return signal == null ? NONE : StatusText.level((int) Hidden.call(signal, "getLevel"), 4);
    }

    private boolean clock24() {
        long now = SystemClock.elapsedRealtime();
        if (now - clockRead < CLOCK_MS) return clock24;
        clockRead = now;
        String pattern = DateFormat.getBestDateTimePattern(Locale.getDefault(), "jmm");
        try {
            clock24 = StatusText.clock24(command.run("/system/bin/cmd", "settings", "get", "system", "time_12_24"), pattern.indexOf('H') >= 0);
        } catch (IOException e) {
            Trace.log("No clock format", e);
        }
        return clock24;
    }

    @Override
    public Runnable watch(Runnable changed) {
        Object battery = AndroidService.find("batteryproperties", BATTERY);
        String name = "android.os.IBatteryStateListener";
        try {
            Object listener = AndroidEvents.listener(name, changed);
            Class<?> type = Hidden.type(name);
            Hidden.call(battery, "registerBatteryStateChangedListener", new Class<?>[] {int.class, type}, EVERY_PROPERTY, listener);
            return () -> Hidden.call(battery, "unregisterBatteryStateChangedListener", new Class<?>[] {type}, listener);
        } catch (RuntimeException e) {
            // Older than Android 17. The Mac then sees a change within a minute.
            Trace.log("No news about the battery", e);
            return () -> {};
        }
    }
}
