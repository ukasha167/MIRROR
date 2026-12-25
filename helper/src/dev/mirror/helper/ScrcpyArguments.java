package dev.mirror.helper;

import dev.mirror.link.LinkMessages.AudioCodec;
import dev.mirror.link.LinkMessages.VideoCodec;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

/** The command that starts scrcpy-server for one session, and how to read what it prints. */
final class ScrcpyArguments {
    /** The server refuses any other. scripts/build-scrcpy-server.sh names the same version. */
    static final String VERSION = "5.2";
    /** Seconds without a control message after which our fork ends itself. */
    private static final int CLIENT_TIMEOUT = 10;
    private static final String DISPLAY_LINE = "New display: ";
    private static final String DISPLAY_ID = "(id=";

    private ScrcpyArguments() {}

    /** A list, not a shell line: no value can turn into a command. */
    static List<String> command(SessionRequest request, String scid) {
        boolean audio = request.audioCodec != AudioCodec.NONE;
        List<String> command = new ArrayList<>(Arrays.asList(
            "app_process", "/", "com.genymobile.scrcpy.Server", VERSION,
            "scid=" + scid,
            "log_level=info",
            "tunnel_forward=true", "send_dummy_byte=true",
            "video=true", "audio=" + audio, "control=true",
            "video_codec=" + (request.videoCodec == VideoCodec.H264 ? "h264" : "h265"),
            "video_bit_rate=" + request.bitRate,
            "max_fps=" + request.maxFps,
            // The virtual display keeps its own size.
            "max_size=0",
            "new_display=" + request.width + "x" + request.height + "/" + request.dpi,
            // The Mac may resize the display with a control message.
            "flex_display=true",
            // The apps of a display that closes move to the phone's screen instead of ending.
            "vd_destroy_content=false",
            // Android's own taskbar would lie over Mirror Home's dock. A display with a home screen has
            // the wallpaper without it. On an Android without such displays the server turns the bars on.
            "vd_system_decorations=false", "vd_home=" + request.systemBars,
            // The keyboard opens on this display, not on the locked phone.
            "display_ime_policy=local",
            "clipboard_autosync=false",
            // The clean-up process restores settings that a virtual display never changes.
            "cleanup=false",
            "client_timeout=" + CLIENT_TIMEOUT));
        if (audio) {
            command.add("audio_codec=" + (request.audioCodec == AudioCodec.OPUS ? "opus" : "raw"));
            // Alarms, ringtones and calls stay on the phone, and the rest can go back to it. See SessionSound.
            command.add("audio_source=playback");
            command.add("audio_switch=true");
        }
        return command;
    }

    /**
     * The display id in a line such as "[server] INFO: New display: 1080x2340/420 (id=57)", or -1.
     * scrcpy-server tells it nowhere else.
     */
    static int displayId(String line) {
        int start = line.indexOf(DISPLAY_LINE);
        if (start < 0) return -1;
        int id = line.indexOf(DISPLAY_ID, start);
        int end = line.indexOf(')', id + 1);
        if (id < 0 || end < 0) return -1;
        try {
            return Integer.parseInt(line.substring(id + DISPLAY_ID.length(), end));
        } catch (NumberFormatException e) {
            return -1;
        }
    }
}
