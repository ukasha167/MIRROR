package dev.mirror.link;

/**
 * How the helper and the Android app exchange notifications, media playback, incoming calls and Live Updates.
 * They meet as in ShareChannel: the helper calls METHOD of the app's provider with a binder and gets the app's
 * binder back. Every call begins with INTERFACE.
 *
 * <pre>
 * To the app
 * SYNC           (no fields)                          push active notifications, calls, Live Updates and Now Playing
 * REPLY          String key, String text              inline RemoteInput reply
 * ACTION         String key, int index                invoke non-reply action 0..2
 * DISMISS        String key                           cancel notification on the phone
 * OPEN           String key, int display              launch contentIntent (or package) on display (0 = phone)
 * MEDIA_COMMAND  int action                           MediaAction value
 * CALL_COMMAND   String key, int action               CallAction value
 * ANSWER_CALL    String key                           press Answer on the call's notification
 * HANG_UP        String key                           press Hang up on it, or on another call of the same app
 * SEEK           long positionMs                      move the song
 *
 * To the helper
 * NOTIFICATION   String key, String app, String appLabel, String title, String text, long timestampMs,
 *                int kind, int clearable, String replyLabel, String actions, String liveStatus,
 *                int progress, long chronometerEndMs, int accentColor, byte[] icon, int redacted, int quiet
 * REMOVED        String key
 * NOW_PLAYING    int active, int playing, String app, String appLabel, String title, String artist,
 *                String album, long durationMs, long positionMs, byte[] artwork
 * </pre>
 */
public final class ContinuityChannel {
    public static final String AUTHORITY = "dev.mirror.companion.continuity";
    public static final String METHOD = "connect";
    public static final String BINDER = "binder";
    public static final String INTERFACE = "dev.mirror.continuity";

    public static final int SYNC = 1;
    public static final int REPLY = 2;
    public static final int ACTION = 3;
    public static final int DISMISS = 4;
    public static final int OPEN = 5;
    public static final int MEDIA_COMMAND = 6;
    public static final int CALL_COMMAND = 7;
    public static final int ANSWER_CALL = 8;
    public static final int HANG_UP = 9;
    public static final int SEEK = 10;

    public static final int NOTIFICATION = 1;
    public static final int REMOVED = 2;
    public static final int NOW_PLAYING = 3;

    private ContinuityChannel() {}
}
