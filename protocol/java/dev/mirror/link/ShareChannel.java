package dev.mirror.link;

/**
 * How the helper and the Android app share files, drags and the clipboard on the phone. They meet as in
 * KeyboardChannel: the helper calls METHOD of the app's provider with a binder and gets the app's binder back.
 *
 * Every call has the interface's name first. FILES is an int with the number of files, and for each one its id as
 * two longs, its name, its MIME type and its size as a long, which is -1 when nobody knows it.
 *
 * <pre>
 * To the app
 * PREPARE_DRAG   int display, int drag, FILES     the next touch in the corner of the display drags these
 * SET_CLIPBOARD  String text, String html, FILES  either may be null
 * PROGRESS       String title, int toPhone, long done, long total   total 0 takes the notice away
 * OPEN_ITEM      id                               answers with int 1 and a file descriptor, or 0 and why
 * CLOSE_CORNER   int display
 *
 * To the helper
 * DRAG_STEP      int drag, int step               a DragStep
 * PHONE_DRAG     int display, int active          an app on the display drags something
 * DRAG_TAKEN     int display, String text, FILES  it was dropped in the corner
 * WANT_FILE      id                               an app opens a file of the Mac. Answers as OPEN_ITEM, after a wait.
 * </pre>
 */
public final class ShareChannel {
    public static final String AUTHORITY = "dev.mirror.companion.share";
    public static final String METHOD = "connect";
    public static final String BINDER = "binder";
    public static final String INTERFACE = "dev.mirror.share";
    public static final String CORNER = "dev.mirror.companion/.share.CornerActivity";
    /** The label of a clip that came from the Mac, so that it does not go back. */
    public static final String LABEL = "Mirror";

    public static final int PREPARE_DRAG = 1;
    public static final int SET_CLIPBOARD = 2;
    public static final int PROGRESS = 3;
    public static final int OPEN_ITEM = 4;
    public static final int CLOSE_CORNER = 5;

    public static final int DRAG_STEP = 1;
    public static final int PHONE_DRAG = 2;
    public static final int DRAG_TAKEN = 3;
    public static final int WANT_FILE = 4;

    private ShareChannel() {}
}
