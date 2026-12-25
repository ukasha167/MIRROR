package dev.mirror.helper;

import java.util.regex.Matcher;
import java.util.regex.Pattern;

/** Reads what Android's own commands print. Holds no Android class, so that tests can run anywhere. */
final class StatusText {
    private static final Pattern SIGNAL = Pattern.compile("\\bRSSI: (-?\\d{1,3})\\b");
    private static final Pattern COLOUR = Pattern.compile("#([0-9a-fA-F]{8})\\s*$");
    /** Android's own steps, in dBm. */
    private static final int[] STEPS = {-88, -77, -66, -55};

    private StatusText() {}

    /**
     * 0 to 4 from "cmd wifi status", or PhoneData.NONE. Without a network there is no "Wifi is connected to" line,
     * and Android then says -127.
     */
    static int wifi(String output) {
        Matcher signal = SIGNAL.matcher(output);
        if (!output.contains("Wifi is connected to") || !signal.find()) return PhoneData.NONE;
        int strength = Integer.parseInt(signal.group(1));
        if (strength <= -127 || strength >= 0) return PhoneData.NONE;
        int level = 0;
        while (level < STEPS.length && strength >= STEPS[level]) level++;
        return level;
    }

    /** setting: "12", "24", or something else when the user left it to the language. */
    static boolean clock24(String setting, boolean languageHas24) {
        String chosen = setting.trim();
        return chosen.equals("24") || !chosen.equals("12") && languageHas24;
    }

    /** ARGB from "cmd overlay lookup", which ends with "#ff474747". 0 when it names no colour. */
    static long colour(String output) {
        Matcher colour = COLOUR.matcher(output);
        return colour.find() ? Long.parseLong(colour.group(1), 16) : 0;
    }

    /** A number between two others, or PhoneData.NONE. */
    static int level(long value, int largest) {
        return value >= 0 && value <= largest ? (int) value : PhoneData.NONE;
    }
}
