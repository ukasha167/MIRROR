package dev.mirror.helper;

import android.os.IBinder;
import android.os.SystemClock;
import android.text.format.DateFormat;
import dev.mirror.link.LinkMessages.PhoneStatus;
import java.io.File;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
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
    private static final int CAPACITY = 4;
    private static final int STATUS = 6;
    private static final int CHARGING = 2;
    private static final int FULL = 5;
    private static final int EVERY_PROPERTY = -1;
    private static final long COMMAND_MS = 1_000;
    private static final int LONGEST_OUTPUT = 64 * 1024;
    /** The user changes the clock's look once in years, and a look costs a process. */
    private static final long CLOCK_MS = 10 * 60_000;

    private final Timers timers;
    private boolean clock24;
    private long clockRead = -CLOCK_MS;

    AndroidData(Timers timers) {
        this.timers = timers;
    }

    private interface Number {
        int read() throws IOException;
    }

    @Override
    public synchronized PhoneStatus read() {
        int battery = number("battery", () -> StatusText.level(property(CAPACITY), 100));
        int charge = number("charging", () -> (int) property(STATUS));
        int wifi = number("Wi-Fi", () -> StatusText.wifi(run("/system/bin/cmd", "wifi", "status")));
        int mobile = number("mobile signal", AndroidData::mobile);
        String zone = (String) Hidden.callStatic("android.os.SystemProperties", "get", new Class<?>[] {String.class}, "persist.sys.timezone");
        return new PhoneStatus(battery, charge == CHARGING || charge == FULL, wifi, mobile, clock24(), zone);
    }

    private static int number(String what, Number number) {
        try {
            return number.read();
        } catch (IOException | RuntimeException e) {
            Trace.log("No " + what, e);
            return NONE;
        }
    }

    private static Object service(String name, String type) {
        IBinder binder = (IBinder) Hidden.callStatic("android.os.ServiceManager", "getService", new Class<?>[] {String.class}, name);
        if (binder == null) throw new UnsupportedOperationException("This phone has no service " + name + ".");
        return Hidden.callStatic(type + "$Stub", "asInterface", new Class<?>[] {IBinder.class}, binder);
    }

    private static long property(int id) {
        Object value = Hidden.create(PROPERTY);
        Hidden.call(service("batteryproperties", BATTERY), "getProperty", new Class<?>[] {int.class, Hidden.type(PROPERTY)}, id, value);
        return (long) Hidden.call(value, "getLong");
    }

    private static int mobile() {
        // SubscriptionManager answers -1 to a program that is not an app.
        int subscription = (int) Hidden.call(service("isub", SIM_CARDS), "getDefaultDataSubId");
        if (subscription < 0) return NONE;
        Object signal = Hidden.call(service("phone", TELEPHONY), "getSignalStrength", new Class<?>[] {int.class}, subscription);
        return signal == null ? NONE : StatusText.level((int) Hidden.call(signal, "getLevel"), 4);
    }

    private boolean clock24() {
        long now = SystemClock.elapsedRealtime();
        if (now - clockRead < CLOCK_MS) return clock24;
        clockRead = now;
        String pattern = DateFormat.getBestDateTimePattern(Locale.getDefault(), "jmm");
        try {
            clock24 = StatusText.clock24(run("/system/bin/cmd", "settings", "get", "system", "time_12_24"), pattern.indexOf('H') >= 0);
        } catch (IOException e) {
            Trace.log("No clock format", e);
        }
        return clock24;
    }

    /** A list, not a shell line. What it prints names the user's network, so it is never logged. */
    private String run(String... command) throws IOException {
        Process process = new ProcessBuilder(command).directory(new File("/")).redirectErrorStream(true).start();
        Timers.Timer limit = timers.after(COMMAND_MS, process::destroyForcibly);
        try (InputStream output = process.getInputStream()) {
            process.getOutputStream().close();
            byte[] text = new byte[LONGEST_OUTPUT];
            int length = 0;
            for (int count; length < text.length && (count = output.read(text, length, text.length - length)) > 0;) length += count;
            return new String(text, 0, length, StandardCharsets.UTF_8);
        } finally {
            limit.cancel();
            process.destroyForcibly();
        }
    }

    @Override
    public Runnable watch(Runnable changed) {
        Object battery = service("batteryproperties", BATTERY);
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
