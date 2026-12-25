package dev.mirror.helper;

import java.util.List;
import java.util.regex.Pattern;

/**
 * The phone's launchable apps, their icons, and starting one on a virtual display.
 *
 * Each call may take some ms. Calls throw UnsupportedOperationException when Android lacks what
 * they need, and another RuntimeException when Android refuses.
 */
interface AppCatalog {
    int MAX_COMPONENT = 512;
    int MAX_PROFILE = 10_000;
    /** Package name, a slash, and an Android class name with no whitespace or control characters. */
    Pattern CLASS_NAME = Pattern.compile("[A-Za-z0-9_.$]+");

    /** Every launchable app across allowed profiles (owner, work, clone). Private Space is excluded. */
    List<Entry> list();

    /** The radius of an icon's corners in thousandths of its side. 500 is a circle. */
    int iconCorner();

    /**
     * A square PNG without the phone's icon shape, and the ARGB colour of the app's start screen, for one
     * launchable component. An empty icon when it is missing.
     */
    Icon icon(String component, int profile);

    /** Launches (component, profile) onto displayId. Throws RuntimeException when Android refuses. */
    void launch(int displayId, String component, int profile);

    /** False for an app that is part of the phone's system, and for one that is not there. */
    boolean canUninstall(String component, int profile);

    /** Uninstalls the app and its data for one profile. Throws RuntimeException when Android refuses. */
    void uninstall(String component, int profile);

    /** Calls changed when packages are installed, updated, removed, or suspended. Returns how to stop. */
    Runnable watch(Runnable changed);

    /** Checks a "package/class" component string that arrived over the network. */
    static boolean isValidComponent(String component) {
        if (component == null || component.length() > MAX_COMPONENT) return false;
        int slash = component.indexOf('/');
        if (slash <= 0 || slash != component.lastIndexOf('/') || slash == component.length() - 1) return false;
        String pkg = component.substring(0, slash);
        String cls = component.substring(slash + 1);
        return PackageName.isValid(pkg) && CLASS_NAME.matcher(cls).matches();
    }

    static boolean isValidProfile(long profile) {
        return profile >= 0 && profile <= MAX_PROFILE;
    }

    final class Entry {
        final String component;
        final int profile;
        final String label;
        final long iconHash;
        final boolean paused;
        final boolean work;

        Entry(String component, int profile, String label, long iconHash, boolean paused, boolean work) {
            this.component = component;
            this.profile = profile;
            this.label = label;
            this.iconHash = iconHash & 0xffffffffL;
            this.paused = paused;
            this.work = work;
        }
    }

    final class Icon {
        static final Icon EMPTY = new Icon(new byte[0], 0);

        final byte[] png;
        /** ARGB colour, or 0 when unknown. */
        final long startColor;

        Icon(byte[] png, long startColor) {
            this.png = png;
            this.startColor = startColor & 0xffffffffL;
        }
    }
}
