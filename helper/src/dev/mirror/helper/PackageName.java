package dev.mirror.helper;

import java.util.regex.Pattern;

/** Checks an Android package name that came over the network. */
final class PackageName {
    /** Android's own rule: two or more parts, each starting with a letter. */
    private static final Pattern VALID =
        Pattern.compile("[A-Za-z][A-Za-z0-9_]*(\\.[A-Za-z][A-Za-z0-9_]*)+");
    /** scrcpy's start message holds the length in one byte. */
    private static final int LONGEST = 255;

    private PackageName() {}

    static boolean isValid(String name) {
        return name.length() <= LONGEST && VALID.matcher(name).matches();
    }
}
