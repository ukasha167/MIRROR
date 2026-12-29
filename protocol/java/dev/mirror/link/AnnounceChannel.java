package dev.mirror.link;

/**
 * How the helper asks the Android app to announce it with Bonjour, so that a Mac notices when the phone joins its
 * Wi-Fi. The shell user has no public way to do that, an app has.
 *
 * The helper calls METHOD of the app's provider with its own BINDER and its PORT, and gets the app's BINDER back.
 * Neither binder takes calls. Each side only watches the other one's: the app takes the announcement back when the
 * helper ends, and the helper asks again when the app ends.
 */
public final class AnnounceChannel {
    public static final String AUTHORITY = "dev.mirror.companion.announce";
    public static final String METHOD = "announce";
    public static final String BINDER = "binder";
    /** The helper's TCP port, an int from 1 to 65535. */
    public static final String PORT = "port";

    /** The Mac's BonjourBrowser.swift and its Info.plist have the same name. */
    public static final String SERVICE_TYPE = "_mirror-link._tcp";
    /** Everybody in the network can read it, so it says nothing about the phone or its owner. */
    public static final String SERVICE_NAME = "Mirror";

    private AnnounceChannel() {}
}
