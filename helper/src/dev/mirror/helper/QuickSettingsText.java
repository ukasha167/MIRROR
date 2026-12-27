package dev.mirror.helper;

import dev.mirror.link.LinkMessages.QuickControl;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/** Parses and validates Android quick settings outputs. Holds no Android class, so tests run anywhere. */
final class QuickSettingsText {
    private static final Pattern VOLUME = Pattern.compile("volume is (\\d+) in range \\[(\\d+)\\.\\.(\\d+)\\]");
    /** At the start of a line: the name of the network may stand further on. */
    private static final Pattern WIFI = Pattern.compile("(?im)^wi-?fi is (enabled|disabled)\\b");

    private QuickSettingsText() {}

    /** Null when the value is valid for the control, otherwise a description of what failed. */
    static String problem(QuickControl control, int value) {
        switch (control) {
            case WIFI:
            case BLUETOOTH:
            case DO_NOT_DISTURB:
            case FLASHLIGHT:
                if (value != PhoneControls.OFF && value != PhoneControls.ON) {
                    return "SetQuickSetting " + control + " has value " + value + ". Expected 0 or 1.";
                }
                return null;
            case BRIGHTNESS:
            case VOLUME:
                if (value < 0 || value > 100) {
                    return "SetQuickSetting " + control + " has value " + value + ". Expected 0 to 100.";
                }
                return null;
            default:
                return "SetQuickSetting control " + control + " is unknown.";
        }
    }

    /** From "cmd wifi status": "Wifi is enabled", which some versions write as "Wi-Fi is enabled". */
    static int wifiEnabled(String output) {
        if (output == null) return PhoneControls.UNKNOWN;
        Matcher matcher = WIFI.matcher(output);
        if (matcher.find()) return matcher.group(1).equalsIgnoreCase("enabled") ? PhoneControls.ON : PhoneControls.OFF;
        return PhoneControls.UNKNOWN;
    }

    /** From "cmd settings get ...": "0" is off, any positive integer (1, 2, 3) is on. */
    static int flag(String output) {
        if (output == null) return PhoneControls.UNKNOWN;
        String text = output.trim();
        if (text.isEmpty() || text.equals("null")) return PhoneControls.UNKNOWN;
        try {
            int number = Integer.parseInt(text);
            if (number < 0) return PhoneControls.UNKNOWN;
            return number == 0 ? PhoneControls.OFF : PhoneControls.ON;
        } catch (NumberFormatException e) {
            return PhoneControls.UNKNOWN;
        }
    }

    /** From "cmd settings get system screen_brightness": 0..255 mapped to 0..100. */
    static int brightnessPercent(String output) {
        if (output == null) return PhoneControls.UNKNOWN;
        String text = output.trim();
        try {
            int raw = Integer.parseInt(text);
            if (raw < 0 || raw > 255) return PhoneControls.UNKNOWN;
            return Math.round(raw * 100f / 255f);
        } catch (NumberFormatException e) {
            return PhoneControls.UNKNOWN;
        }
    }

    /** From "cmd display get-brightness --unit percentage": the place of Android's own slider, as "50.0". */
    static int sliderPercent(String output) {
        if (output == null) return PhoneControls.UNKNOWN;
        try {
            float percent = Float.parseFloat(output.trim());
            return percent >= 0 && percent <= 100 ? Math.round(percent) : PhoneControls.UNKNOWN;
        } catch (NumberFormatException e) {
            return PhoneControls.UNKNOWN;
        }
    }

    /** Maps 0..100 per cent to Android's 0..255 screen brightness. */
    static int brightnessRaw(int percent) {
        int clamped = Math.max(0, Math.min(100, percent));
        return Math.round(clamped * 255f / 100f);
    }

    /** Parses "cmd media_session volume --stream 3 --get": [current, max] or null. */
    static int[] volumeRange(String output) {
        if (output == null) return null;
        Matcher matcher = VOLUME.matcher(output);
        if (!matcher.find()) return null;
        try {
            int current = Integer.parseInt(matcher.group(1));
            int min = Integer.parseInt(matcher.group(2));
            int max = Integer.parseInt(matcher.group(3));
            if (max <= min || current < min || current > max) return null;
            return new int[] {current - min, max - min, min};
        } catch (NumberFormatException e) {
            return null;
        }
    }

    /** Media volume 0..100 per cent, or UNKNOWN. */
    static int volumePercent(String output) {
        int[] range = volumeRange(output);
        if (range == null) return PhoneControls.UNKNOWN;
        return Math.round(range[0] * 100f / range[1]);
    }

    /** Maps 0..100 per cent to a volume step in [min..min+span]. */
    static int volumeStep(int percent, int min, int span) {
        if (span <= 0) return min;
        int clamped = Math.max(0, Math.min(100, percent));
        return min + Math.round(clamped * span / 100f);
    }
}
