package dev.mirror.link;

/**
 * What the helper and the Android app's own screens tell each other about the Mac. They meet as in KeyboardChannel: the
 * helper calls METHOD of the app's provider with a binder and gets the app's binder back.
 *
 * Android ends the app at times. The helper then connects again and sends STATE: soon while a Mac is connected, and
 * otherwise when the app runs again for the announcement. The app cannot call first: Android accepts no observer of an
 * app's address from the helper, which is no app ("Failed to find PID").
 *
 * Every call has the interface's name first. FILE is its id as two longs, its name, its MIME type and its size as a
 * long, which is -1 when nobody knows it. FILES is an int with their number, and then each FILE.
 *
 * <pre>
 * To the app
 * STATE       String name, int reach, int sessions      name is empty until the Mac has told it
 * MOVED       FILE, int toPhone, int inDownload         a whole file arrived on the other side
 *
 * To the helper
 * LOOK        the user looks at the app: check whether the Mac is near, and send STATE
 * GIVE        String text, FILES                        answers with int 1, or 0 when no Mac takes it
 * GIVE_AGAIN  FILE, int inDownload                      the same for a file that MOVED told. 0: it is gone
 * DISCONNECT  ends every session
 * FORGET      ends the pairing and the helper
 * </pre>
 *
 * The helper reads the files of GIVE with OPEN_ITEM of ShareChannel.
 */
public final class MacChannel {
    public static final String AUTHORITY = "dev.mirror.companion.mac";
    public static final String METHOD = "connect";
    public static final String BINDER = "binder";
    public static final String INTERFACE = "dev.mirror.mac";

    public static final int STATE = 1;
    public static final int MOVED = 2;

    public static final int LOOK = 1;
    public static final int GIVE = 2;
    public static final int GIVE_AGAIN = 3;
    public static final int DISCONNECT = 4;
    public static final int FORGET = 5;

    /** Values of reach. */
    public static final int AWAY = 0;
    /** The Mac answers in the network, but Mirror on it holds no connection. */
    public static final int NEARBY = 1;
    public static final int CONNECTED = 2;

    private MacChannel() {}
}
