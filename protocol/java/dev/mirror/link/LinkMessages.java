// Generated from protocol/link.json by protocol/generate.py. Do not edit.
package dev.mirror.link;

import java.util.Arrays;
import java.util.Objects;
import java.util.UUID;

public final class LinkMessages {
    public static final int MAJOR = 1;
    public static final int MINOR = 22;
    /** The largest payload before Welcome, in bytes. */
    public static final int LIMIT_BEFORE_WELCOME = 4096;

    private LinkMessages() {}

    /** The side that sends a message. */
    public enum Side { MAC, PHONE }

    public enum Channel {
        CONTROL(1, 1048576),
        VIDEO(2, 8388608),
        AUDIO(3, 65536),
        FILES(4, 4198400);

        public final int value;
        /** The largest payload after Welcome, in bytes. */
        public final int limit;

        Channel(int value, int limit) {
            this.value = value;
            this.limit = limit;
        }

        static Channel read(PayloadReader reader, String field) throws LinkException {
            int value = reader.u8(field);
            for (Channel known : values()) {
                if (known.value == value) return known;
            }
            throw reader.unknownValue("Channel", field, value);
        }
    }

    public enum VideoCodec {
        H264(1),
        H265(2);

        public final int value;

        VideoCodec(int value) {
            this.value = value;
        }

        static VideoCodec read(PayloadReader reader, String field) throws LinkException {
            int value = reader.u8(field);
            for (VideoCodec known : values()) {
                if (known.value == value) return known;
            }
            throw reader.unknownValue("VideoCodec", field, value);
        }
    }

    public enum AudioCodec {
        NONE(0),
        PCM(1),
        OPUS(2);

        public final int value;

        AudioCodec(int value) {
            this.value = value;
        }

        static AudioCodec read(PayloadReader reader, String field) throws LinkException {
            int value = reader.u8(field);
            for (AudioCodec known : values()) {
                if (known.value == value) return known;
            }
            throw reader.unknownValue("AudioCodec", field, value);
        }
    }

    public enum ErrorCode {
        UNSUPPORTED_VERSION(1),
        MALFORMED_MESSAGE(2),
        MESSAGE_TOO_LARGE(3),
        UNEXPECTED_MESSAGE(4),
        UNKNOWN_SESSION(5),
        TOO_MANY_SESSIONS(6),
        DISPLAY_FAILED(7),
        ENCODER_FAILED(8),
        HELPER_STOPPING(9);

        public final int value;

        ErrorCode(int value) {
            this.value = value;
        }

        static ErrorCode read(PayloadReader reader, String field) throws LinkException {
            int value = reader.u8(field);
            for (ErrorCode known : values()) {
                if (known.value == value) return known;
            }
            throw reader.unknownValue("ErrorCode", field, value);
        }
    }

    public enum EndReason {
        CLOSED_BY_MAC(1),
        MAC_SILENT(2),
        STOPPED_ON_PHONE(3),
        DISPLAY_LOST(4),
        HELPER_STOPPING(5);

        public final int value;

        EndReason(int value) {
            this.value = value;
        }

        static EndReason read(PayloadReader reader, String field) throws LinkException {
            int value = reader.u8(field);
            for (EndReason known : values()) {
                if (known.value == value) return known;
            }
            throw reader.unknownValue("EndReason", field, value);
        }
    }

    public enum HomeOutcome {
        OPENED(1),
        NOT_INSTALLED(2),
        FAILED(3);

        public final int value;

        HomeOutcome(int value) {
            this.value = value;
        }

        static HomeOutcome read(PayloadReader reader, String field) throws LinkException {
            int value = reader.u8(field);
            for (HomeOutcome known : values()) {
                if (known.value == value) return known;
            }
            throw reader.unknownValue("HomeOutcome", field, value);
        }
    }

    public enum TaskAction {
        BRING_TO_FRONT(1),
        END(2);

        public final int value;

        TaskAction(int value) {
            this.value = value;
        }

        static TaskAction read(PayloadReader reader, String field) throws LinkException {
            int value = reader.u8(field);
            for (TaskAction known : values()) {
                if (known.value == value) return known;
            }
            throw reader.unknownValue("TaskAction", field, value);
        }
    }

    public enum TaskOutcome {
        DONE(1),
        NOT_ON_DISPLAY(2),
        NOT_SUPPORTED(3),
        FAILED(4);

        public final int value;

        TaskOutcome(int value) {
            this.value = value;
        }

        static TaskOutcome read(PayloadReader reader, String field) throws LinkException {
            int value = reader.u8(field);
            for (TaskOutcome known : values()) {
                if (known.value == value) return known;
            }
            throw reader.unknownValue("TaskOutcome", field, value);
        }
    }

    public enum TouchpadAction {
        BEGIN(0),
        END(1),
        MOVE(2),
        STOP(3);

        public final int value;

        TouchpadAction(int value) {
            this.value = value;
        }

        static TouchpadAction read(PayloadReader reader, String field) throws LinkException {
            int value = reader.u8(field);
            for (TouchpadAction known : values()) {
                if (known.value == value) return known;
            }
            throw reader.unknownValue("TouchpadAction", field, value);
        }
    }

    public enum TextAction {
        INSERT(0),
        MARK(1),
        UNMARK(2);

        public final int value;

        TextAction(int value) {
            this.value = value;
        }

        static TextAction read(PayloadReader reader, String field) throws LinkException {
            int value = reader.u8(field);
            for (TextAction known : values()) {
                if (known.value == value) return known;
            }
            throw reader.unknownValue("TextAction", field, value);
        }
    }

    public enum TextKind {
        NONE(0),
        TEXT(1),
        PASSWORD(2);

        public final int value;

        TextKind(int value) {
            this.value = value;
        }

        static TextKind read(PayloadReader reader, String field) throws LinkException {
            int value = reader.u8(field);
            for (TextKind known : values()) {
                if (known.value == value) return known;
            }
            throw reader.unknownValue("TextKind", field, value);
        }
    }

    public enum FileOutcome {
        DONE(1),
        BAD_NAME(2),
        NO_SPACE(3),
        BAD_BLOCK(4),
        FAILED(5);

        public final int value;

        FileOutcome(int value) {
            this.value = value;
        }

        static FileOutcome read(PayloadReader reader, String field) throws LinkException {
            int value = reader.u8(field);
            for (FileOutcome known : values()) {
                if (known.value == value) return known;
            }
            throw reader.unknownValue("FileOutcome", field, value);
        }
    }

    public enum DragStep {
        READY(1),
        STARTED(2),
        ACCEPTED(3),
        REFUSED(4),
        FAILED(5);

        public final int value;

        DragStep(int value) {
            this.value = value;
        }

        static DragStep read(PayloadReader reader, String field) throws LinkException {
            int value = reader.u8(field);
            for (DragStep known : values()) {
                if (known.value == value) return known;
            }
            throw reader.unknownValue("DragStep", field, value);
        }
    }

    public enum QuickControl {
        WIFI(1),
        BLUETOOTH(2),
        DO_NOT_DISTURB(3),
        FLASHLIGHT(4),
        BRIGHTNESS(5),
        VOLUME(6);

        public final int value;

        QuickControl(int value) {
            this.value = value;
        }

        static QuickControl read(PayloadReader reader, String field) throws LinkException {
            int value = reader.u8(field);
            for (QuickControl known : values()) {
                if (known.value == value) return known;
            }
            throw reader.unknownValue("QuickControl", field, value);
        }
    }

    public enum NotificationKind {
        ALERT(1),
        CALL(2),
        LIVE_UPDATE(3),
        ONGOING_CALL(4);

        public final int value;

        NotificationKind(int value) {
            this.value = value;
        }

        static NotificationKind read(PayloadReader reader, String field) throws LinkException {
            int value = reader.u8(field);
            for (NotificationKind known : values()) {
                if (known.value == value) return known;
            }
            throw reader.unknownValue("NotificationKind", field, value);
        }
    }

    public enum MediaAction {
        PLAY(1),
        PAUSE(2),
        TOGGLE(3),
        NEXT(4),
        PREVIOUS(5);

        public final int value;

        MediaAction(int value) {
            this.value = value;
        }

        static MediaAction read(PayloadReader reader, String field) throws LinkException {
            int value = reader.u8(field);
            for (MediaAction known : values()) {
                if (known.value == value) return known;
            }
            throw reader.unknownValue("MediaAction", field, value);
        }
    }

    public enum CallAction {
        DECLINE(1),
        SILENCE(2);

        public final int value;

        CallAction(int value) {
            this.value = value;
        }

        static CallAction read(PayloadReader reader, String field) throws LinkException {
            int value = reader.u8(field);
            for (CallAction known : values()) {
                if (known.value == value) return known;
            }
            throw reader.unknownValue("CallAction", field, value);
        }
    }

    public enum CallPhase {
        CONNECTING(1),
        TALKING(2),
        ENDED(3),
        FAILED(4);

        public final int value;

        CallPhase(int value) {
            this.value = value;
        }

        static CallPhase read(PayloadReader reader, String field) throws LinkException {
            int value = reader.u8(field);
            for (CallPhase known : values()) {
                if (known.value == value) return known;
            }
            throw reader.unknownValue("CallPhase", field, value);
        }
    }

    public enum Type {
        HELLO(1, 0, Side.MAC, null),
        WELCOME(2, 0, Side.PHONE, null),
        FAILURE(3, 0, Side.PHONE, null),
        PING(4, 0, Side.MAC, Channel.CONTROL),
        PONG(5, 0, Side.PHONE, Channel.CONTROL),
        OPEN_SESSION(16, 0, Side.MAC, Channel.CONTROL),
        SESSION_OPENED(17, 0, Side.PHONE, Channel.CONTROL),
        CLOSE_SESSION(18, 0, Side.MAC, Channel.CONTROL),
        SESSION_ENDED(19, 0, Side.PHONE, Channel.CONTROL),
        SET_BIT_RATE(20, 0, Side.MAC, Channel.CONTROL),
        REQUEST_KEY_FRAME(21, 0, Side.MAC, Channel.CONTROL),
        SET_VIDEO_PAUSED(22, 0, Side.MAC, Channel.CONTROL),
        SCRCPY_CONTROL(23, 0, Side.MAC, Channel.CONTROL),
        SCRCPY_DEVICE(24, 0, Side.PHONE, Channel.CONTROL),
        LINK_REPORT(25, 0, Side.PHONE, Channel.CONTROL),
        OPEN_HOME(26, 1, Side.MAC, Channel.CONTROL),
        HOME_RESULT(27, 1, Side.PHONE, Channel.CONTROL),
        RESIZE_DISPLAY(28, 3, Side.MAC, Channel.CONTROL),
        PHONE_SCREEN(29, 3, Side.PHONE, Channel.CONTROL),
        VIDEO_CONFIG(32, 0, Side.PHONE, Channel.VIDEO),
        VIDEO_FRAME(33, 0, Side.PHONE, Channel.VIDEO),
        AUDIO_CONFIG(48, 0, Side.PHONE, Channel.AUDIO),
        AUDIO_PACKET(49, 0, Side.PHONE, Channel.AUDIO),
        LIST_TASKS(64, 2, Side.MAC, Channel.CONTROL),
        TASK_INFO(65, 2, Side.PHONE, Channel.CONTROL),
        TASK_LIST(66, 2, Side.PHONE, Channel.CONTROL),
        GET_TASK_PICTURE(67, 2, Side.MAC, Channel.CONTROL),
        TASK_PICTURE(68, 2, Side.PHONE, Channel.CONTROL),
        TASK_COMMAND(69, 2, Side.MAC, Channel.CONTROL),
        TASK_RESULT(70, 2, Side.PHONE, Channel.CONTROL),
        FRONT_APP(71, 4, Side.PHONE, Channel.CONTROL),
        RESERVE_BARS(72, 4, Side.MAC, Channel.CONTROL),
        BARS_RESERVED(73, 4, Side.PHONE, Channel.CONTROL),
        CHECK_HIDDEN(74, 4, Side.MAC, Channel.CONTROL),
        HIDDEN_RESULT(75, 4, Side.PHONE, Channel.CONTROL),
        GO_BACK(76, 4, Side.MAC, Channel.CONTROL),
        BACK_RESULT(77, 4, Side.PHONE, Channel.CONTROL),
        OPEN_ON_PHONE(78, 4, Side.MAC, Channel.CONTROL),
        OPENED_ON_PHONE(79, 4, Side.PHONE, Channel.CONTROL),
        PHONE_STATUS(80, 4, Side.PHONE, Channel.CONTROL),
        PHONE_STYLE(81, 4, Side.PHONE, Channel.CONTROL),
        APP_ON_PHONE(82, 4, Side.PHONE, Channel.CONTROL),
        LIST_APPS(83, 5, Side.MAC, Channel.CONTROL),
        APP_ENTRY(84, 5, Side.PHONE, Channel.CONTROL),
        APP_LIST(85, 5, Side.PHONE, Channel.CONTROL),
        APPS_CHANGED(86, 5, Side.PHONE, Channel.CONTROL),
        GET_APP_ICON(87, 5, Side.MAC, Channel.CONTROL),
        APP_ICON(88, 5, Side.PHONE, Channel.CONTROL),
        LAUNCH_APP(89, 5, Side.MAC, Channel.CONTROL),
        LAUNCH_RESULT(90, 5, Side.PHONE, Channel.CONTROL),
        GET_WALLPAPER(91, 6, Side.MAC, Channel.CONTROL),
        PHONE_WALLPAPER(92, 6, Side.PHONE, Channel.CONTROL),
        CHECK_UNINSTALL(93, 7, Side.MAC, Channel.CONTROL),
        UNINSTALL_APP(94, 7, Side.MAC, Channel.CONTROL),
        UNINSTALL_RESULT(95, 7, Side.PHONE, Channel.CONTROL),
        CONFIRM_ON_PHONE(96, 8, Side.PHONE, Channel.CONTROL),
        TOUCHPAD_SCROLL(97, 9, Side.MAC, Channel.CONTROL),
        TOUCH_PAIR(98, 10, Side.MAC, Channel.CONTROL),
        EDIT_TEXT(99, 11, Side.MAC, Channel.CONTROL),
        PRESS_KEY(100, 11, Side.MAC, Channel.CONTROL),
        TEXT_FIELD(101, 11, Side.PHONE, Channel.CONTROL),
        TEXT_CARET(102, 11, Side.PHONE, Channel.CONTROL),
        HARD_KEYBOARD(103, 12, Side.PHONE, Channel.CONTROL),
        HARD_KEYS(104, 12, Side.MAC, Channel.CONTROL),
        BACK_GESTURE(105, 13, Side.MAC, Channel.CONTROL),
        APP_DEPTH(106, 13, Side.PHONE, Channel.CONTROL),
        BACK_TARGET(107, 13, Side.PHONE, Channel.CONTROL),
        SHARE_FILE(108, 15, Side.MAC, Channel.CONTROL),
        PREPARE_DRAG(109, 15, Side.MAC, Channel.CONTROL),
        DRAG_STATE(110, 15, Side.PHONE, Channel.CONTROL),
        WANT_FILE(111, 15, Side.PHONE, Channel.CONTROL),
        FILE_UNAVAILABLE(112, 15, Side.MAC, Channel.CONTROL),
        PHONE_DRAG(113, 15, Side.PHONE, Channel.CONTROL),
        PHONE_ITEM(114, 15, Side.PHONE, Channel.CONTROL),
        PHONE_DRAG_TAKEN(115, 15, Side.PHONE, Channel.CONTROL),
        LIST_RECENTS(116, 15, Side.MAC, Channel.CONTROL),
        RECENT_FILE(117, 15, Side.PHONE, Channel.CONTROL),
        RECENT_LIST(118, 15, Side.PHONE, Channel.CONTROL),
        GET_THUMBNAIL(119, 15, Side.MAC, Channel.CONTROL),
        THUMBNAIL(120, 15, Side.PHONE, Channel.CONTROL),
        WATCH_CLIPBOARD(121, 15, Side.MAC, Channel.CONTROL),
        SET_CLIPBOARD(122, 15, Side.MAC, Channel.CONTROL),
        PHONE_CLIPBOARD(123, 15, Side.PHONE, Channel.CONTROL),
        SHOW_PROGRESS(124, 15, Side.MAC, Channel.CONTROL),
        SHOW_SAVED(125, 15, Side.MAC, Channel.CONTROL),
        SHOW_DOWNLOADS(126, 16, Side.MAC, Channel.CONTROL),
        GET_QUICK_SETTINGS(145, 17, Side.MAC, Channel.CONTROL),
        QUICK_SETTINGS_STATE(146, 17, Side.PHONE, Channel.CONTROL),
        SET_QUICK_SETTING(147, 17, Side.MAC, Channel.CONTROL),
        WATCH_CONTINUITY(148, 18, Side.MAC, Channel.CONTROL),
        PHONE_NOTIFICATION(149, 18, Side.PHONE, Channel.CONTROL),
        NOTIFICATION_REMOVED(150, 18, Side.PHONE, Channel.CONTROL),
        NOTIFICATION_REPLY(151, 18, Side.MAC, Channel.CONTROL),
        NOTIFICATION_ACTION(152, 18, Side.MAC, Channel.CONTROL),
        DISMISS_NOTIFICATION(153, 18, Side.MAC, Channel.CONTROL),
        OPEN_NOTIFICATION(154, 18, Side.MAC, Channel.CONTROL),
        NOW_PLAYING(155, 18, Side.PHONE, Channel.CONTROL),
        MEDIA_COMMAND(156, 18, Side.MAC, Channel.CONTROL),
        CALL_COMMAND(157, 18, Side.MAC, Channel.CONTROL),
        ANSWER_CALL(158, 19, Side.MAC, Channel.CONTROL),
        HANG_UP_CALL(159, 19, Side.MAC, Channel.CONTROL),
        CALL_STATE(160, 19, Side.PHONE, Channel.CONTROL),
        CALLER_VOICE(161, 19, Side.PHONE, Channel.CONTROL),
        MAC_VOICE(162, 19, Side.MAC, Channel.CONTROL),
        SEEK_MEDIA(163, 21, Side.MAC, Channel.CONTROL),
        ABOUT_MAC(164, 22, Side.MAC, Channel.CONTROL),
        PHONE_GIVES(165, 22, Side.PHONE, Channel.CONTROL),
        PHONE_FORGETS(166, 22, Side.PHONE, Channel.CONTROL),
        OPEN_TRANSFER(128, 14, Side.MAC, Channel.FILES),
        TRANSFER_OPENED(129, 14, Side.PHONE, Channel.FILES),
        OFFER_FILE(130, 14, Side.MAC, Channel.FILES),
        FILE_HELD(131, 14, Side.PHONE, Channel.FILES),
        FILE_BLOCK(132, 14, Side.MAC, Channel.FILES),
        BLOCK_SAVED(133, 14, Side.PHONE, Channel.FILES),
        FINISH_FILE(134, 14, Side.MAC, Channel.FILES),
        MAKE_FOLDER(135, 14, Side.MAC, Channel.FILES),
        FILE_RESULT(136, 14, Side.PHONE, Channel.FILES),
        FINISH_TRANSFER(137, 14, Side.MAC, Channel.FILES),
        TRANSFER_FINISHED(138, 14, Side.PHONE, Channel.FILES),
        DROP_TRANSFER(139, 14, Side.MAC, Channel.FILES),
        OPEN_SHARED(140, 15, Side.MAC, Channel.FILES),
        FETCH_FILE(141, 15, Side.MAC, Channel.FILES),
        FETCH_STARTED(142, 15, Side.PHONE, Channel.FILES),
        FETCH_DATA(143, 15, Side.PHONE, Channel.FILES),
        FETCH_ENDED(144, 15, Side.PHONE, Channel.FILES);

        public final int value;
        /** The minor version that added it. Above 0, an older reader may skip it. */
        public final int since;
        public final Side sender;
        /** Null for a message that travels on every channel. */
        public final Channel channel;

        Type(int value, int since, Side sender, Channel channel) {
            this.value = value;
            this.since = since;
            this.sender = sender;
            this.channel = channel;
        }

        /** Null when no message has this number. */
        static Type of(int value) {
            switch (value) {
                case 1: return HELLO;
                case 2: return WELCOME;
                case 3: return FAILURE;
                case 4: return PING;
                case 5: return PONG;
                case 16: return OPEN_SESSION;
                case 17: return SESSION_OPENED;
                case 18: return CLOSE_SESSION;
                case 19: return SESSION_ENDED;
                case 20: return SET_BIT_RATE;
                case 21: return REQUEST_KEY_FRAME;
                case 22: return SET_VIDEO_PAUSED;
                case 23: return SCRCPY_CONTROL;
                case 24: return SCRCPY_DEVICE;
                case 25: return LINK_REPORT;
                case 26: return OPEN_HOME;
                case 27: return HOME_RESULT;
                case 28: return RESIZE_DISPLAY;
                case 29: return PHONE_SCREEN;
                case 32: return VIDEO_CONFIG;
                case 33: return VIDEO_FRAME;
                case 48: return AUDIO_CONFIG;
                case 49: return AUDIO_PACKET;
                case 64: return LIST_TASKS;
                case 65: return TASK_INFO;
                case 66: return TASK_LIST;
                case 67: return GET_TASK_PICTURE;
                case 68: return TASK_PICTURE;
                case 69: return TASK_COMMAND;
                case 70: return TASK_RESULT;
                case 71: return FRONT_APP;
                case 72: return RESERVE_BARS;
                case 73: return BARS_RESERVED;
                case 74: return CHECK_HIDDEN;
                case 75: return HIDDEN_RESULT;
                case 76: return GO_BACK;
                case 77: return BACK_RESULT;
                case 78: return OPEN_ON_PHONE;
                case 79: return OPENED_ON_PHONE;
                case 80: return PHONE_STATUS;
                case 81: return PHONE_STYLE;
                case 82: return APP_ON_PHONE;
                case 83: return LIST_APPS;
                case 84: return APP_ENTRY;
                case 85: return APP_LIST;
                case 86: return APPS_CHANGED;
                case 87: return GET_APP_ICON;
                case 88: return APP_ICON;
                case 89: return LAUNCH_APP;
                case 90: return LAUNCH_RESULT;
                case 91: return GET_WALLPAPER;
                case 92: return PHONE_WALLPAPER;
                case 93: return CHECK_UNINSTALL;
                case 94: return UNINSTALL_APP;
                case 95: return UNINSTALL_RESULT;
                case 96: return CONFIRM_ON_PHONE;
                case 97: return TOUCHPAD_SCROLL;
                case 98: return TOUCH_PAIR;
                case 99: return EDIT_TEXT;
                case 100: return PRESS_KEY;
                case 101: return TEXT_FIELD;
                case 102: return TEXT_CARET;
                case 103: return HARD_KEYBOARD;
                case 104: return HARD_KEYS;
                case 105: return BACK_GESTURE;
                case 106: return APP_DEPTH;
                case 107: return BACK_TARGET;
                case 108: return SHARE_FILE;
                case 109: return PREPARE_DRAG;
                case 110: return DRAG_STATE;
                case 111: return WANT_FILE;
                case 112: return FILE_UNAVAILABLE;
                case 113: return PHONE_DRAG;
                case 114: return PHONE_ITEM;
                case 115: return PHONE_DRAG_TAKEN;
                case 116: return LIST_RECENTS;
                case 117: return RECENT_FILE;
                case 118: return RECENT_LIST;
                case 119: return GET_THUMBNAIL;
                case 120: return THUMBNAIL;
                case 121: return WATCH_CLIPBOARD;
                case 122: return SET_CLIPBOARD;
                case 123: return PHONE_CLIPBOARD;
                case 124: return SHOW_PROGRESS;
                case 125: return SHOW_SAVED;
                case 126: return SHOW_DOWNLOADS;
                case 145: return GET_QUICK_SETTINGS;
                case 146: return QUICK_SETTINGS_STATE;
                case 147: return SET_QUICK_SETTING;
                case 148: return WATCH_CONTINUITY;
                case 149: return PHONE_NOTIFICATION;
                case 150: return NOTIFICATION_REMOVED;
                case 151: return NOTIFICATION_REPLY;
                case 152: return NOTIFICATION_ACTION;
                case 153: return DISMISS_NOTIFICATION;
                case 154: return OPEN_NOTIFICATION;
                case 155: return NOW_PLAYING;
                case 156: return MEDIA_COMMAND;
                case 157: return CALL_COMMAND;
                case 158: return ANSWER_CALL;
                case 159: return HANG_UP_CALL;
                case 160: return CALL_STATE;
                case 161: return CALLER_VOICE;
                case 162: return MAC_VOICE;
                case 163: return SEEK_MEDIA;
                case 164: return ABOUT_MAC;
                case 165: return PHONE_GIVES;
                case 166: return PHONE_FORGETS;
                case 128: return OPEN_TRANSFER;
                case 129: return TRANSFER_OPENED;
                case 130: return OFFER_FILE;
                case 131: return FILE_HELD;
                case 132: return FILE_BLOCK;
                case 133: return BLOCK_SAVED;
                case 134: return FINISH_FILE;
                case 135: return MAKE_FOLDER;
                case 136: return FILE_RESULT;
                case 137: return FINISH_TRANSFER;
                case 138: return TRANSFER_FINISHED;
                case 139: return DROP_TRANSFER;
                case 140: return OPEN_SHARED;
                case 141: return FETCH_FILE;
                case 142: return FETCH_STARTED;
                case 143: return FETCH_DATA;
                case 144: return FETCH_ENDED;
                default: return null;
            }
        }
    }

    static LinkMessage read(Type type, PayloadReader reader) throws LinkException {
        switch (type) {
            case HELLO: return new Hello(reader);
            case WELCOME: return new Welcome(reader);
            case FAILURE: return new Failure(reader);
            case PING: return new Ping(reader);
            case PONG: return new Pong(reader);
            case OPEN_SESSION: return new OpenSession(reader);
            case SESSION_OPENED: return new SessionOpened(reader);
            case CLOSE_SESSION: return new CloseSession(reader);
            case SESSION_ENDED: return new SessionEnded(reader);
            case SET_BIT_RATE: return new SetBitRate(reader);
            case REQUEST_KEY_FRAME: return new RequestKeyFrame();
            case SET_VIDEO_PAUSED: return new SetVideoPaused(reader);
            case SCRCPY_CONTROL: return new ScrcpyControl(reader);
            case SCRCPY_DEVICE: return new ScrcpyDevice(reader);
            case LINK_REPORT: return new LinkReport(reader);
            case OPEN_HOME: return new OpenHome();
            case HOME_RESULT: return new HomeResult(reader);
            case RESIZE_DISPLAY: return new ResizeDisplay(reader);
            case PHONE_SCREEN: return new PhoneScreen(reader);
            case VIDEO_CONFIG: return new VideoConfig(reader);
            case VIDEO_FRAME: return new VideoFrame(reader);
            case AUDIO_CONFIG: return new AudioConfig(reader);
            case AUDIO_PACKET: return new AudioPacket(reader);
            case LIST_TASKS: return new ListTasks(reader);
            case TASK_INFO: return new TaskInfo(reader);
            case TASK_LIST: return new TaskList(reader);
            case GET_TASK_PICTURE: return new GetTaskPicture(reader);
            case TASK_PICTURE: return new TaskPicture(reader);
            case TASK_COMMAND: return new TaskCommand(reader);
            case TASK_RESULT: return new TaskResult(reader);
            case FRONT_APP: return new FrontApp(reader);
            case RESERVE_BARS: return new ReserveBars(reader);
            case BARS_RESERVED: return new BarsReserved(reader);
            case CHECK_HIDDEN: return new CheckHidden();
            case HIDDEN_RESULT: return new HiddenResult(reader);
            case GO_BACK: return new GoBack();
            case BACK_RESULT: return new BackResult(reader);
            case OPEN_ON_PHONE: return new OpenOnPhone(reader);
            case OPENED_ON_PHONE: return new OpenedOnPhone(reader);
            case PHONE_STATUS: return new PhoneStatus(reader);
            case PHONE_STYLE: return new PhoneStyle(reader);
            case APP_ON_PHONE: return new AppOnPhone(reader);
            case LIST_APPS: return new ListApps(reader);
            case APP_ENTRY: return new AppEntry(reader);
            case APP_LIST: return new AppList(reader);
            case APPS_CHANGED: return new AppsChanged();
            case GET_APP_ICON: return new GetAppIcon(reader);
            case APP_ICON: return new AppIcon(reader);
            case LAUNCH_APP: return new LaunchApp(reader);
            case LAUNCH_RESULT: return new LaunchResult(reader);
            case GET_WALLPAPER: return new GetWallpaper(reader);
            case PHONE_WALLPAPER: return new PhoneWallpaper(reader);
            case CHECK_UNINSTALL: return new CheckUninstall(reader);
            case UNINSTALL_APP: return new UninstallApp(reader);
            case UNINSTALL_RESULT: return new UninstallResult(reader);
            case CONFIRM_ON_PHONE: return new ConfirmOnPhone(reader);
            case TOUCHPAD_SCROLL: return new TouchpadScroll(reader);
            case TOUCH_PAIR: return new TouchPair(reader);
            case EDIT_TEXT: return new EditText(reader);
            case PRESS_KEY: return new PressKey(reader);
            case TEXT_FIELD: return new TextField(reader);
            case TEXT_CARET: return new TextCaret(reader);
            case HARD_KEYBOARD: return new HardKeyboard(reader);
            case HARD_KEYS: return new HardKeys(reader);
            case BACK_GESTURE: return new BackGesture(reader);
            case APP_DEPTH: return new AppDepth(reader);
            case BACK_TARGET: return new BackTarget(reader);
            case SHARE_FILE: return new ShareFile(reader);
            case PREPARE_DRAG: return new PrepareDrag(reader);
            case DRAG_STATE: return new DragState(reader);
            case WANT_FILE: return new WantFile(reader);
            case FILE_UNAVAILABLE: return new FileUnavailable(reader);
            case PHONE_DRAG: return new PhoneDrag(reader);
            case PHONE_ITEM: return new PhoneItem(reader);
            case PHONE_DRAG_TAKEN: return new PhoneDragTaken(reader);
            case LIST_RECENTS: return new ListRecents(reader);
            case RECENT_FILE: return new RecentFile(reader);
            case RECENT_LIST: return new RecentList(reader);
            case GET_THUMBNAIL: return new GetThumbnail(reader);
            case THUMBNAIL: return new Thumbnail(reader);
            case WATCH_CLIPBOARD: return new WatchClipboard(reader);
            case SET_CLIPBOARD: return new SetClipboard(reader);
            case PHONE_CLIPBOARD: return new PhoneClipboard(reader);
            case SHOW_PROGRESS: return new ShowProgress(reader);
            case SHOW_SAVED: return new ShowSaved(reader);
            case SHOW_DOWNLOADS: return new ShowDownloads(reader);
            case GET_QUICK_SETTINGS: return new GetQuickSettings();
            case QUICK_SETTINGS_STATE: return new QuickSettingsState(reader);
            case SET_QUICK_SETTING: return new SetQuickSetting(reader);
            case WATCH_CONTINUITY: return new WatchContinuity(reader);
            case PHONE_NOTIFICATION: return new PhoneNotification(reader);
            case NOTIFICATION_REMOVED: return new NotificationRemoved(reader);
            case NOTIFICATION_REPLY: return new NotificationReply(reader);
            case NOTIFICATION_ACTION: return new NotificationAction(reader);
            case DISMISS_NOTIFICATION: return new DismissNotification(reader);
            case OPEN_NOTIFICATION: return new OpenNotification(reader);
            case NOW_PLAYING: return new NowPlaying(reader);
            case MEDIA_COMMAND: return new MediaCommand(reader);
            case CALL_COMMAND: return new CallCommand(reader);
            case ANSWER_CALL: return new AnswerCall(reader);
            case HANG_UP_CALL: return new HangUpCall(reader);
            case CALL_STATE: return new CallState(reader);
            case CALLER_VOICE: return new CallerVoice(reader);
            case MAC_VOICE: return new MacVoice(reader);
            case SEEK_MEDIA: return new SeekMedia(reader);
            case ABOUT_MAC: return new AboutMac(reader);
            case PHONE_GIVES: return new PhoneGives(reader);
            case PHONE_FORGETS: return new PhoneForgets();
            case OPEN_TRANSFER: return new OpenTransfer(reader);
            case TRANSFER_OPENED: return new TransferOpened(reader);
            case OFFER_FILE: return new OfferFile(reader);
            case FILE_HELD: return new FileHeld(reader);
            case FILE_BLOCK: return new FileBlock(reader);
            case BLOCK_SAVED: return new BlockSaved(reader);
            case FINISH_FILE: return new FinishFile(reader);
            case MAKE_FOLDER: return new MakeFolder(reader);
            case FILE_RESULT: return new FileResult(reader);
            case FINISH_TRANSFER: return new FinishTransfer(reader);
            case TRANSFER_FINISHED: return new TransferFinished(reader);
            case DROP_TRANSFER: return new DropTransfer();
            case OPEN_SHARED: return new OpenShared(reader);
            case FETCH_FILE: return new FetchFile(reader);
            case FETCH_STARTED: return new FetchStarted(reader);
            case FETCH_DATA: return new FetchData(reader);
            case FETCH_ENDED: return new FetchEnded(reader);
            default: throw new AssertionError("no reader for " + type);
        }
    }

    public static final class Hello implements LinkMessage {
        public final int major;
        public final int minor;
        public final Channel channel;
        public final UUID session;
        public final String build;

        public Hello(int major, int minor, Channel channel, UUID session, String build) {
            this.major = major;
            this.minor = minor;
            this.channel = channel;
            this.session = session;
            this.build = build;
        }

        Hello(PayloadReader reader) throws LinkException {
            major = reader.u8("major");
            minor = reader.u8("minor");
            channel = Channel.read(reader, "channel");
            session = reader.id("session");
            build = reader.string("build");
        }

        @Override public Type type() {
            return Type.HELLO;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u8(major, "major");
            writer.u8(minor, "minor");
            writer.u8(channel.value, "channel");
            writer.id(session, "session");
            writer.string(build, "build");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof Hello)) return false;
            Hello other = (Hello) object;
            return major == other.major
                && minor == other.minor
                && Objects.equals(channel, other.channel)
                && Objects.equals(session, other.session)
                && Objects.equals(build, other.build);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.HELLO, major, minor, channel, session, build);
        }
    }

    public static final class Welcome implements LinkMessage {
        public final int major;
        public final int minor;
        public final String build;
        public final String model;
        public final int heldSessions;

        public Welcome(int major, int minor, String build, String model, int heldSessions) {
            this.major = major;
            this.minor = minor;
            this.build = build;
            this.model = model;
            this.heldSessions = heldSessions;
        }

        Welcome(PayloadReader reader) throws LinkException {
            major = reader.u8("major");
            minor = reader.u8("minor");
            build = reader.string("build");
            model = reader.string("model");
            heldSessions = reader.u8("heldSessions");
        }

        @Override public Type type() {
            return Type.WELCOME;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u8(major, "major");
            writer.u8(minor, "minor");
            writer.string(build, "build");
            writer.string(model, "model");
            writer.u8(heldSessions, "heldSessions");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof Welcome)) return false;
            Welcome other = (Welcome) object;
            return major == other.major
                && minor == other.minor
                && Objects.equals(build, other.build)
                && Objects.equals(model, other.model)
                && heldSessions == other.heldSessions;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.WELCOME, major, minor, build, model, heldSessions);
        }
    }

    public static final class Failure implements LinkMessage {
        public final ErrorCode code;
        public final String detail;

        public Failure(ErrorCode code, String detail) {
            this.code = code;
            this.detail = detail;
        }

        Failure(PayloadReader reader) throws LinkException {
            code = ErrorCode.read(reader, "code");
            detail = reader.string("detail");
        }

        @Override public Type type() {
            return Type.FAILURE;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u8(code.value, "code");
            writer.string(detail, "detail");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof Failure)) return false;
            Failure other = (Failure) object;
            return Objects.equals(code, other.code)
                && Objects.equals(detail, other.detail);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.FAILURE, code, detail);
        }
    }

    public static final class Ping implements LinkMessage {
        public final long sequence;
        public final long macTimeUs;

        public Ping(long sequence, long macTimeUs) {
            this.sequence = sequence;
            this.macTimeUs = macTimeUs;
        }

        Ping(PayloadReader reader) throws LinkException {
            sequence = reader.u32("sequence");
            macTimeUs = reader.u64("macTimeUs");
        }

        @Override public Type type() {
            return Type.PING;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(sequence, "sequence");
            writer.u64(macTimeUs, "macTimeUs");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof Ping)) return false;
            Ping other = (Ping) object;
            return sequence == other.sequence
                && macTimeUs == other.macTimeUs;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.PING, sequence, macTimeUs);
        }
    }

    public static final class Pong implements LinkMessage {
        public final long sequence;
        public final long macTimeUs;
        public final long phoneTimeUs;

        public Pong(long sequence, long macTimeUs, long phoneTimeUs) {
            this.sequence = sequence;
            this.macTimeUs = macTimeUs;
            this.phoneTimeUs = phoneTimeUs;
        }

        Pong(PayloadReader reader) throws LinkException {
            sequence = reader.u32("sequence");
            macTimeUs = reader.u64("macTimeUs");
            phoneTimeUs = reader.u64("phoneTimeUs");
        }

        @Override public Type type() {
            return Type.PONG;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(sequence, "sequence");
            writer.u64(macTimeUs, "macTimeUs");
            writer.u64(phoneTimeUs, "phoneTimeUs");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof Pong)) return false;
            Pong other = (Pong) object;
            return sequence == other.sequence
                && macTimeUs == other.macTimeUs
                && phoneTimeUs == other.phoneTimeUs;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.PONG, sequence, macTimeUs, phoneTimeUs);
        }
    }

    public static final class OpenSession implements LinkMessage {
        public final UUID session;
        public final int width;
        public final int height;
        public final int dpi;
        public final int maxFps;
        public final boolean systemBars;
        public final VideoCodec videoCodec;
        public final long bitRate;
        public final AudioCodec audioCodec;
        public final String startApp;

        public OpenSession(UUID session, int width, int height, int dpi, int maxFps, boolean systemBars, VideoCodec videoCodec, long bitRate, AudioCodec audioCodec, String startApp) {
            this.session = session;
            this.width = width;
            this.height = height;
            this.dpi = dpi;
            this.maxFps = maxFps;
            this.systemBars = systemBars;
            this.videoCodec = videoCodec;
            this.bitRate = bitRate;
            this.audioCodec = audioCodec;
            this.startApp = startApp;
        }

        OpenSession(PayloadReader reader) throws LinkException {
            session = reader.id("session");
            width = reader.u16("width");
            height = reader.u16("height");
            dpi = reader.u16("dpi");
            maxFps = reader.u8("maxFps");
            systemBars = reader.bool("systemBars");
            videoCodec = VideoCodec.read(reader, "videoCodec");
            bitRate = reader.u32("bitRate");
            audioCodec = AudioCodec.read(reader, "audioCodec");
            startApp = reader.string("startApp");
        }

        @Override public Type type() {
            return Type.OPEN_SESSION;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.id(session, "session");
            writer.u16(width, "width");
            writer.u16(height, "height");
            writer.u16(dpi, "dpi");
            writer.u8(maxFps, "maxFps");
            writer.bool(systemBars, "systemBars");
            writer.u8(videoCodec.value, "videoCodec");
            writer.u32(bitRate, "bitRate");
            writer.u8(audioCodec.value, "audioCodec");
            writer.string(startApp, "startApp");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof OpenSession)) return false;
            OpenSession other = (OpenSession) object;
            return Objects.equals(session, other.session)
                && width == other.width
                && height == other.height
                && dpi == other.dpi
                && maxFps == other.maxFps
                && systemBars == other.systemBars
                && Objects.equals(videoCodec, other.videoCodec)
                && bitRate == other.bitRate
                && Objects.equals(audioCodec, other.audioCodec)
                && Objects.equals(startApp, other.startApp);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.OPEN_SESSION, session, width, height, dpi, maxFps, systemBars, videoCodec, bitRate, audioCodec, startApp);
        }
    }

    public static final class SessionOpened implements LinkMessage {
        public final UUID session;
        public final boolean resumed;
        public final long displayId;
        public final int width;
        public final int height;

        public SessionOpened(UUID session, boolean resumed, long displayId, int width, int height) {
            this.session = session;
            this.resumed = resumed;
            this.displayId = displayId;
            this.width = width;
            this.height = height;
        }

        SessionOpened(PayloadReader reader) throws LinkException {
            session = reader.id("session");
            resumed = reader.bool("resumed");
            displayId = reader.u32("displayId");
            width = reader.u16("width");
            height = reader.u16("height");
        }

        @Override public Type type() {
            return Type.SESSION_OPENED;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.id(session, "session");
            writer.bool(resumed, "resumed");
            writer.u32(displayId, "displayId");
            writer.u16(width, "width");
            writer.u16(height, "height");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof SessionOpened)) return false;
            SessionOpened other = (SessionOpened) object;
            return Objects.equals(session, other.session)
                && resumed == other.resumed
                && displayId == other.displayId
                && width == other.width
                && height == other.height;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.SESSION_OPENED, session, resumed, displayId, width, height);
        }
    }

    public static final class CloseSession implements LinkMessage {
        public final UUID session;

        public CloseSession(UUID session) {
            this.session = session;
        }

        CloseSession(PayloadReader reader) throws LinkException {
            session = reader.id("session");
        }

        @Override public Type type() {
            return Type.CLOSE_SESSION;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.id(session, "session");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof CloseSession)) return false;
            CloseSession other = (CloseSession) object;
            return Objects.equals(session, other.session);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.CLOSE_SESSION, session);
        }
    }

    public static final class SessionEnded implements LinkMessage {
        public final UUID session;
        public final EndReason reason;

        public SessionEnded(UUID session, EndReason reason) {
            this.session = session;
            this.reason = reason;
        }

        SessionEnded(PayloadReader reader) throws LinkException {
            session = reader.id("session");
            reason = EndReason.read(reader, "reason");
        }

        @Override public Type type() {
            return Type.SESSION_ENDED;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.id(session, "session");
            writer.u8(reason.value, "reason");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof SessionEnded)) return false;
            SessionEnded other = (SessionEnded) object;
            return Objects.equals(session, other.session)
                && Objects.equals(reason, other.reason);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.SESSION_ENDED, session, reason);
        }
    }

    public static final class SetBitRate implements LinkMessage {
        public final long bitsPerSecond;

        public SetBitRate(long bitsPerSecond) {
            this.bitsPerSecond = bitsPerSecond;
        }

        SetBitRate(PayloadReader reader) throws LinkException {
            bitsPerSecond = reader.u32("bitsPerSecond");
        }

        @Override public Type type() {
            return Type.SET_BIT_RATE;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(bitsPerSecond, "bitsPerSecond");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof SetBitRate)) return false;
            SetBitRate other = (SetBitRate) object;
            return bitsPerSecond == other.bitsPerSecond;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.SET_BIT_RATE, bitsPerSecond);
        }
    }

    public static final class RequestKeyFrame implements LinkMessage {
        public RequestKeyFrame() {
        }

        @Override public Type type() {
            return Type.REQUEST_KEY_FRAME;
        }

        @Override public void write(PayloadWriter writer) {
        }

        @Override public boolean equals(Object object) {
            return object instanceof RequestKeyFrame;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.REQUEST_KEY_FRAME);
        }
    }

    public static final class SetVideoPaused implements LinkMessage {
        public final boolean paused;

        public SetVideoPaused(boolean paused) {
            this.paused = paused;
        }

        SetVideoPaused(PayloadReader reader) throws LinkException {
            paused = reader.bool("paused");
        }

        @Override public Type type() {
            return Type.SET_VIDEO_PAUSED;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.bool(paused, "paused");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof SetVideoPaused)) return false;
            SetVideoPaused other = (SetVideoPaused) object;
            return paused == other.paused;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.SET_VIDEO_PAUSED, paused);
        }
    }

    public static final class ScrcpyControl implements LinkMessage {
        public final byte[] message;

        public ScrcpyControl(byte[] message) {
            this.message = message;
        }

        ScrcpyControl(PayloadReader reader) throws LinkException {
            message = reader.bytes("message");
        }

        @Override public Type type() {
            return Type.SCRCPY_CONTROL;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.bytes(message, "message");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof ScrcpyControl)) return false;
            ScrcpyControl other = (ScrcpyControl) object;
            return Arrays.equals(message, other.message);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.SCRCPY_CONTROL, Arrays.hashCode(message));
        }
    }

    public static final class ScrcpyDevice implements LinkMessage {
        public final byte[] message;

        public ScrcpyDevice(byte[] message) {
            this.message = message;
        }

        ScrcpyDevice(PayloadReader reader) throws LinkException {
            message = reader.bytes("message");
        }

        @Override public Type type() {
            return Type.SCRCPY_DEVICE;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.bytes(message, "message");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof ScrcpyDevice)) return false;
            ScrcpyDevice other = (ScrcpyDevice) object;
            return Arrays.equals(message, other.message);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.SCRCPY_DEVICE, Arrays.hashCode(message));
        }
    }

    public static final class LinkReport implements LinkMessage {
        public final long queuedBytes;
        public final int oldestQueuedMs;
        public final long droppedFrames;
        public final long bitRate;

        public LinkReport(long queuedBytes, int oldestQueuedMs, long droppedFrames, long bitRate) {
            this.queuedBytes = queuedBytes;
            this.oldestQueuedMs = oldestQueuedMs;
            this.droppedFrames = droppedFrames;
            this.bitRate = bitRate;
        }

        LinkReport(PayloadReader reader) throws LinkException {
            queuedBytes = reader.u32("queuedBytes");
            oldestQueuedMs = reader.u16("oldestQueuedMs");
            droppedFrames = reader.u32("droppedFrames");
            bitRate = reader.u32("bitRate");
        }

        @Override public Type type() {
            return Type.LINK_REPORT;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(queuedBytes, "queuedBytes");
            writer.u16(oldestQueuedMs, "oldestQueuedMs");
            writer.u32(droppedFrames, "droppedFrames");
            writer.u32(bitRate, "bitRate");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof LinkReport)) return false;
            LinkReport other = (LinkReport) object;
            return queuedBytes == other.queuedBytes
                && oldestQueuedMs == other.oldestQueuedMs
                && droppedFrames == other.droppedFrames
                && bitRate == other.bitRate;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.LINK_REPORT, queuedBytes, oldestQueuedMs, droppedFrames, bitRate);
        }
    }

    public static final class OpenHome implements LinkMessage {
        public OpenHome() {
        }

        @Override public Type type() {
            return Type.OPEN_HOME;
        }

        @Override public void write(PayloadWriter writer) {
        }

        @Override public boolean equals(Object object) {
            return object instanceof OpenHome;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.OPEN_HOME);
        }
    }

    public static final class HomeResult implements LinkMessage {
        public final HomeOutcome outcome;
        public final String detail;

        public HomeResult(HomeOutcome outcome, String detail) {
            this.outcome = outcome;
            this.detail = detail;
        }

        HomeResult(PayloadReader reader) throws LinkException {
            outcome = HomeOutcome.read(reader, "outcome");
            detail = reader.string("detail");
        }

        @Override public Type type() {
            return Type.HOME_RESULT;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u8(outcome.value, "outcome");
            writer.string(detail, "detail");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof HomeResult)) return false;
            HomeResult other = (HomeResult) object;
            return Objects.equals(outcome, other.outcome)
                && Objects.equals(detail, other.detail);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.HOME_RESULT, outcome, detail);
        }
    }

    public static final class ResizeDisplay implements LinkMessage {
        public final int width;
        public final int height;
        public final int dpi;

        public ResizeDisplay(int width, int height, int dpi) {
            this.width = width;
            this.height = height;
            this.dpi = dpi;
        }

        ResizeDisplay(PayloadReader reader) throws LinkException {
            width = reader.u16("width");
            height = reader.u16("height");
            dpi = reader.u16("dpi");
        }

        @Override public Type type() {
            return Type.RESIZE_DISPLAY;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u16(width, "width");
            writer.u16(height, "height");
            writer.u16(dpi, "dpi");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof ResizeDisplay)) return false;
            ResizeDisplay other = (ResizeDisplay) object;
            return width == other.width
                && height == other.height
                && dpi == other.dpi;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.RESIZE_DISPLAY, width, height, dpi);
        }
    }

    public static final class PhoneScreen implements LinkMessage {
        public final int width;
        public final int height;
        public final int dpi;

        public PhoneScreen(int width, int height, int dpi) {
            this.width = width;
            this.height = height;
            this.dpi = dpi;
        }

        PhoneScreen(PayloadReader reader) throws LinkException {
            width = reader.u16("width");
            height = reader.u16("height");
            dpi = reader.u16("dpi");
        }

        @Override public Type type() {
            return Type.PHONE_SCREEN;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u16(width, "width");
            writer.u16(height, "height");
            writer.u16(dpi, "dpi");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof PhoneScreen)) return false;
            PhoneScreen other = (PhoneScreen) object;
            return width == other.width
                && height == other.height
                && dpi == other.dpi;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.PHONE_SCREEN, width, height, dpi);
        }
    }

    public static final class VideoConfig implements LinkMessage {
        public final VideoCodec codec;
        public final int width;
        public final int height;
        public final byte[] parameterSets;

        public VideoConfig(VideoCodec codec, int width, int height, byte[] parameterSets) {
            this.codec = codec;
            this.width = width;
            this.height = height;
            this.parameterSets = parameterSets;
        }

        VideoConfig(PayloadReader reader) throws LinkException {
            codec = VideoCodec.read(reader, "codec");
            width = reader.u16("width");
            height = reader.u16("height");
            parameterSets = reader.bytes("parameterSets");
        }

        @Override public Type type() {
            return Type.VIDEO_CONFIG;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u8(codec.value, "codec");
            writer.u16(width, "width");
            writer.u16(height, "height");
            writer.bytes(parameterSets, "parameterSets");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof VideoConfig)) return false;
            VideoConfig other = (VideoConfig) object;
            return Objects.equals(codec, other.codec)
                && width == other.width
                && height == other.height
                && Arrays.equals(parameterSets, other.parameterSets);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.VIDEO_CONFIG, codec, width, height, Arrays.hashCode(parameterSets));
        }
    }

    public static final class VideoFrame implements LinkMessage {
        public final long timeUs;
        public final boolean keyFrame;
        public final byte[] data;

        public VideoFrame(long timeUs, boolean keyFrame, byte[] data) {
            this.timeUs = timeUs;
            this.keyFrame = keyFrame;
            this.data = data;
        }

        VideoFrame(PayloadReader reader) throws LinkException {
            timeUs = reader.u64("timeUs");
            keyFrame = reader.bool("keyFrame");
            data = reader.bytes("data");
        }

        @Override public Type type() {
            return Type.VIDEO_FRAME;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u64(timeUs, "timeUs");
            writer.bool(keyFrame, "keyFrame");
            writer.bytes(data, "data");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof VideoFrame)) return false;
            VideoFrame other = (VideoFrame) object;
            return timeUs == other.timeUs
                && keyFrame == other.keyFrame
                && Arrays.equals(data, other.data);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.VIDEO_FRAME, timeUs, keyFrame, Arrays.hashCode(data));
        }
    }

    public static final class AudioConfig implements LinkMessage {
        public final AudioCodec codec;
        public final long sampleRate;
        public final int channels;
        public final byte[] setup;

        public AudioConfig(AudioCodec codec, long sampleRate, int channels, byte[] setup) {
            this.codec = codec;
            this.sampleRate = sampleRate;
            this.channels = channels;
            this.setup = setup;
        }

        AudioConfig(PayloadReader reader) throws LinkException {
            codec = AudioCodec.read(reader, "codec");
            sampleRate = reader.u32("sampleRate");
            channels = reader.u8("channels");
            setup = reader.bytes("setup");
        }

        @Override public Type type() {
            return Type.AUDIO_CONFIG;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u8(codec.value, "codec");
            writer.u32(sampleRate, "sampleRate");
            writer.u8(channels, "channels");
            writer.bytes(setup, "setup");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof AudioConfig)) return false;
            AudioConfig other = (AudioConfig) object;
            return Objects.equals(codec, other.codec)
                && sampleRate == other.sampleRate
                && channels == other.channels
                && Arrays.equals(setup, other.setup);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.AUDIO_CONFIG, codec, sampleRate, channels, Arrays.hashCode(setup));
        }
    }

    public static final class AudioPacket implements LinkMessage {
        public final long timeUs;
        public final byte[] data;

        public AudioPacket(long timeUs, byte[] data) {
            this.timeUs = timeUs;
            this.data = data;
        }

        AudioPacket(PayloadReader reader) throws LinkException {
            timeUs = reader.u64("timeUs");
            data = reader.bytes("data");
        }

        @Override public Type type() {
            return Type.AUDIO_PACKET;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u64(timeUs, "timeUs");
            writer.bytes(data, "data");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof AudioPacket)) return false;
            AudioPacket other = (AudioPacket) object;
            return timeUs == other.timeUs
                && Arrays.equals(data, other.data);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.AUDIO_PACKET, timeUs, Arrays.hashCode(data));
        }
    }

    public static final class ListTasks implements LinkMessage {
        public final long request;

        public ListTasks(long request) {
            this.request = request;
        }

        ListTasks(PayloadReader reader) throws LinkException {
            request = reader.u32("request");
        }

        @Override public Type type() {
            return Type.LIST_TASKS;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(request, "request");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof ListTasks)) return false;
            ListTasks other = (ListTasks) object;
            return request == other.request;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.LIST_TASKS, request);
        }
    }

    public static final class TaskInfo implements LinkMessage {
        public final long request;
        public final long task;
        public final String app;
        public final String label;
        public final boolean visible;
        public final boolean hasPicture;

        public TaskInfo(long request, long task, String app, String label, boolean visible, boolean hasPicture) {
            this.request = request;
            this.task = task;
            this.app = app;
            this.label = label;
            this.visible = visible;
            this.hasPicture = hasPicture;
        }

        TaskInfo(PayloadReader reader) throws LinkException {
            request = reader.u32("request");
            task = reader.u32("task");
            app = reader.string("app");
            label = reader.string("label");
            visible = reader.bool("visible");
            hasPicture = reader.bool("hasPicture");
        }

        @Override public Type type() {
            return Type.TASK_INFO;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(request, "request");
            writer.u32(task, "task");
            writer.string(app, "app");
            writer.string(label, "label");
            writer.bool(visible, "visible");
            writer.bool(hasPicture, "hasPicture");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof TaskInfo)) return false;
            TaskInfo other = (TaskInfo) object;
            return request == other.request
                && task == other.task
                && Objects.equals(app, other.app)
                && Objects.equals(label, other.label)
                && visible == other.visible
                && hasPicture == other.hasPicture;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.TASK_INFO, request, task, app, label, visible, hasPicture);
        }
    }

    public static final class TaskList implements LinkMessage {
        public final long request;
        public final TaskOutcome outcome;
        public final int count;
        public final String detail;

        public TaskList(long request, TaskOutcome outcome, int count, String detail) {
            this.request = request;
            this.outcome = outcome;
            this.count = count;
            this.detail = detail;
        }

        TaskList(PayloadReader reader) throws LinkException {
            request = reader.u32("request");
            outcome = TaskOutcome.read(reader, "outcome");
            count = reader.u8("count");
            detail = reader.string("detail");
        }

        @Override public Type type() {
            return Type.TASK_LIST;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(request, "request");
            writer.u8(outcome.value, "outcome");
            writer.u8(count, "count");
            writer.string(detail, "detail");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof TaskList)) return false;
            TaskList other = (TaskList) object;
            return request == other.request
                && Objects.equals(outcome, other.outcome)
                && count == other.count
                && Objects.equals(detail, other.detail);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.TASK_LIST, request, outcome, count, detail);
        }
    }

    public static final class GetTaskPicture implements LinkMessage {
        public final long request;
        public final long task;

        public GetTaskPicture(long request, long task) {
            this.request = request;
            this.task = task;
        }

        GetTaskPicture(PayloadReader reader) throws LinkException {
            request = reader.u32("request");
            task = reader.u32("task");
        }

        @Override public Type type() {
            return Type.GET_TASK_PICTURE;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(request, "request");
            writer.u32(task, "task");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof GetTaskPicture)) return false;
            GetTaskPicture other = (GetTaskPicture) object;
            return request == other.request
                && task == other.task;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.GET_TASK_PICTURE, request, task);
        }
    }

    public static final class TaskPicture implements LinkMessage {
        public final long request;
        public final long task;
        public final int width;
        public final int height;
        public final byte[] jpeg;
        public final byte[] icon;

        public TaskPicture(long request, long task, int width, int height, byte[] jpeg, byte[] icon) {
            this.request = request;
            this.task = task;
            this.width = width;
            this.height = height;
            this.jpeg = jpeg;
            this.icon = icon;
        }

        TaskPicture(PayloadReader reader) throws LinkException {
            request = reader.u32("request");
            task = reader.u32("task");
            width = reader.u16("width");
            height = reader.u16("height");
            jpeg = reader.bytes("jpeg");
            icon = reader.bytes("icon");
        }

        @Override public Type type() {
            return Type.TASK_PICTURE;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(request, "request");
            writer.u32(task, "task");
            writer.u16(width, "width");
            writer.u16(height, "height");
            writer.bytes(jpeg, "jpeg");
            writer.bytes(icon, "icon");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof TaskPicture)) return false;
            TaskPicture other = (TaskPicture) object;
            return request == other.request
                && task == other.task
                && width == other.width
                && height == other.height
                && Arrays.equals(jpeg, other.jpeg)
                && Arrays.equals(icon, other.icon);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.TASK_PICTURE, request, task, width, height, Arrays.hashCode(jpeg), Arrays.hashCode(icon));
        }
    }

    public static final class TaskCommand implements LinkMessage {
        public final long request;
        public final long task;
        public final TaskAction action;

        public TaskCommand(long request, long task, TaskAction action) {
            this.request = request;
            this.task = task;
            this.action = action;
        }

        TaskCommand(PayloadReader reader) throws LinkException {
            request = reader.u32("request");
            task = reader.u32("task");
            action = TaskAction.read(reader, "action");
        }

        @Override public Type type() {
            return Type.TASK_COMMAND;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(request, "request");
            writer.u32(task, "task");
            writer.u8(action.value, "action");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof TaskCommand)) return false;
            TaskCommand other = (TaskCommand) object;
            return request == other.request
                && task == other.task
                && Objects.equals(action, other.action);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.TASK_COMMAND, request, task, action);
        }
    }

    public static final class TaskResult implements LinkMessage {
        public final long request;
        public final long task;
        public final TaskOutcome outcome;
        public final String detail;

        public TaskResult(long request, long task, TaskOutcome outcome, String detail) {
            this.request = request;
            this.task = task;
            this.outcome = outcome;
            this.detail = detail;
        }

        TaskResult(PayloadReader reader) throws LinkException {
            request = reader.u32("request");
            task = reader.u32("task");
            outcome = TaskOutcome.read(reader, "outcome");
            detail = reader.string("detail");
        }

        @Override public Type type() {
            return Type.TASK_RESULT;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(request, "request");
            writer.u32(task, "task");
            writer.u8(outcome.value, "outcome");
            writer.string(detail, "detail");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof TaskResult)) return false;
            TaskResult other = (TaskResult) object;
            return request == other.request
                && task == other.task
                && Objects.equals(outcome, other.outcome)
                && Objects.equals(detail, other.detail);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.TASK_RESULT, request, task, outcome, detail);
        }
    }

    public static final class FrontApp implements LinkMessage {
        public final long task;
        public final String app;
        public final String label;
        public final boolean hidesTopBar;
        public final boolean hidesBottomBar;

        public FrontApp(long task, String app, String label, boolean hidesTopBar, boolean hidesBottomBar) {
            this.task = task;
            this.app = app;
            this.label = label;
            this.hidesTopBar = hidesTopBar;
            this.hidesBottomBar = hidesBottomBar;
        }

        FrontApp(PayloadReader reader) throws LinkException {
            task = reader.u32("task");
            app = reader.string("app");
            label = reader.string("label");
            hidesTopBar = reader.bool("hidesTopBar");
            hidesBottomBar = reader.bool("hidesBottomBar");
        }

        @Override public Type type() {
            return Type.FRONT_APP;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(task, "task");
            writer.string(app, "app");
            writer.string(label, "label");
            writer.bool(hidesTopBar, "hidesTopBar");
            writer.bool(hidesBottomBar, "hidesBottomBar");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof FrontApp)) return false;
            FrontApp other = (FrontApp) object;
            return task == other.task
                && Objects.equals(app, other.app)
                && Objects.equals(label, other.label)
                && hidesTopBar == other.hidesTopBar
                && hidesBottomBar == other.hidesBottomBar;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.FRONT_APP, task, app, label, hidesTopBar, hidesBottomBar);
        }
    }

    public static final class ReserveBars implements LinkMessage {
        public final int top;
        public final int bottom;

        public ReserveBars(int top, int bottom) {
            this.top = top;
            this.bottom = bottom;
        }

        ReserveBars(PayloadReader reader) throws LinkException {
            top = reader.u16("top");
            bottom = reader.u16("bottom");
        }

        @Override public Type type() {
            return Type.RESERVE_BARS;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u16(top, "top");
            writer.u16(bottom, "bottom");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof ReserveBars)) return false;
            ReserveBars other = (ReserveBars) object;
            return top == other.top
                && bottom == other.bottom;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.RESERVE_BARS, top, bottom);
        }
    }

    public static final class BarsReserved implements LinkMessage {
        public final TaskOutcome outcome;
        public final String detail;

        public BarsReserved(TaskOutcome outcome, String detail) {
            this.outcome = outcome;
            this.detail = detail;
        }

        BarsReserved(PayloadReader reader) throws LinkException {
            outcome = TaskOutcome.read(reader, "outcome");
            detail = reader.string("detail");
        }

        @Override public Type type() {
            return Type.BARS_RESERVED;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u8(outcome.value, "outcome");
            writer.string(detail, "detail");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof BarsReserved)) return false;
            BarsReserved other = (BarsReserved) object;
            return Objects.equals(outcome, other.outcome)
                && Objects.equals(detail, other.detail);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.BARS_RESERVED, outcome, detail);
        }
    }

    public static final class CheckHidden implements LinkMessage {
        public CheckHidden() {
        }

        @Override public Type type() {
            return Type.CHECK_HIDDEN;
        }

        @Override public void write(PayloadWriter writer) {
        }

        @Override public boolean equals(Object object) {
            return object instanceof CheckHidden;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.CHECK_HIDDEN);
        }
    }

    public static final class HiddenResult implements LinkMessage {
        public final long task;
        public final boolean hidden;

        public HiddenResult(long task, boolean hidden) {
            this.task = task;
            this.hidden = hidden;
        }

        HiddenResult(PayloadReader reader) throws LinkException {
            task = reader.u32("task");
            hidden = reader.bool("hidden");
        }

        @Override public Type type() {
            return Type.HIDDEN_RESULT;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(task, "task");
            writer.bool(hidden, "hidden");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof HiddenResult)) return false;
            HiddenResult other = (HiddenResult) object;
            return task == other.task
                && hidden == other.hidden;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.HIDDEN_RESULT, task, hidden);
        }
    }

    public static final class GoBack implements LinkMessage {
        public GoBack() {
        }

        @Override public Type type() {
            return Type.GO_BACK;
        }

        @Override public void write(PayloadWriter writer) {
        }

        @Override public boolean equals(Object object) {
            return object instanceof GoBack;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.GO_BACK);
        }
    }

    public static final class BackResult implements LinkMessage {
        public final TaskOutcome outcome;
        public final String detail;

        public BackResult(TaskOutcome outcome, String detail) {
            this.outcome = outcome;
            this.detail = detail;
        }

        BackResult(PayloadReader reader) throws LinkException {
            outcome = TaskOutcome.read(reader, "outcome");
            detail = reader.string("detail");
        }

        @Override public Type type() {
            return Type.BACK_RESULT;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u8(outcome.value, "outcome");
            writer.string(detail, "detail");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof BackResult)) return false;
            BackResult other = (BackResult) object;
            return Objects.equals(outcome, other.outcome)
                && Objects.equals(detail, other.detail);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.BACK_RESULT, outcome, detail);
        }
    }

    public static final class OpenOnPhone implements LinkMessage {
        public final long task;

        public OpenOnPhone(long task) {
            this.task = task;
        }

        OpenOnPhone(PayloadReader reader) throws LinkException {
            task = reader.u32("task");
        }

        @Override public Type type() {
            return Type.OPEN_ON_PHONE;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(task, "task");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof OpenOnPhone)) return false;
            OpenOnPhone other = (OpenOnPhone) object;
            return task == other.task;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.OPEN_ON_PHONE, task);
        }
    }

    public static final class OpenedOnPhone implements LinkMessage {
        public final TaskOutcome outcome;
        public final String detail;

        public OpenedOnPhone(TaskOutcome outcome, String detail) {
            this.outcome = outcome;
            this.detail = detail;
        }

        OpenedOnPhone(PayloadReader reader) throws LinkException {
            outcome = TaskOutcome.read(reader, "outcome");
            detail = reader.string("detail");
        }

        @Override public Type type() {
            return Type.OPENED_ON_PHONE;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u8(outcome.value, "outcome");
            writer.string(detail, "detail");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof OpenedOnPhone)) return false;
            OpenedOnPhone other = (OpenedOnPhone) object;
            return Objects.equals(outcome, other.outcome)
                && Objects.equals(detail, other.detail);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.OPENED_ON_PHONE, outcome, detail);
        }
    }

    public static final class PhoneStatus implements LinkMessage {
        public final int battery;
        public final boolean charging;
        public final int wifi;
        public final int mobile;
        public final boolean clock24;
        public final String timeZone;

        public PhoneStatus(int battery, boolean charging, int wifi, int mobile, boolean clock24, String timeZone) {
            this.battery = battery;
            this.charging = charging;
            this.wifi = wifi;
            this.mobile = mobile;
            this.clock24 = clock24;
            this.timeZone = timeZone;
        }

        PhoneStatus(PayloadReader reader) throws LinkException {
            battery = reader.u8("battery");
            charging = reader.bool("charging");
            wifi = reader.u8("wifi");
            mobile = reader.u8("mobile");
            clock24 = reader.bool("clock24");
            timeZone = reader.string("timeZone");
        }

        @Override public Type type() {
            return Type.PHONE_STATUS;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u8(battery, "battery");
            writer.bool(charging, "charging");
            writer.u8(wifi, "wifi");
            writer.u8(mobile, "mobile");
            writer.bool(clock24, "clock24");
            writer.string(timeZone, "timeZone");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof PhoneStatus)) return false;
            PhoneStatus other = (PhoneStatus) object;
            return battery == other.battery
                && charging == other.charging
                && wifi == other.wifi
                && mobile == other.mobile
                && clock24 == other.clock24
                && Objects.equals(timeZone, other.timeZone);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.PHONE_STATUS, battery, charging, wifi, mobile, clock24, timeZone);
        }
    }

    public static final class PhoneStyle implements LinkMessage {
        public final int textScale;
        public final boolean batteryPercent;
        public final long backArrow;
        public final long backDisc;

        public PhoneStyle(int textScale, boolean batteryPercent, long backArrow, long backDisc) {
            this.textScale = textScale;
            this.batteryPercent = batteryPercent;
            this.backArrow = backArrow;
            this.backDisc = backDisc;
        }

        PhoneStyle(PayloadReader reader) throws LinkException {
            textScale = reader.u16("textScale");
            batteryPercent = reader.bool("batteryPercent");
            backArrow = reader.u32("backArrow");
            backDisc = reader.u32("backDisc");
        }

        @Override public Type type() {
            return Type.PHONE_STYLE;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u16(textScale, "textScale");
            writer.bool(batteryPercent, "batteryPercent");
            writer.u32(backArrow, "backArrow");
            writer.u32(backDisc, "backDisc");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof PhoneStyle)) return false;
            PhoneStyle other = (PhoneStyle) object;
            return textScale == other.textScale
                && batteryPercent == other.batteryPercent
                && backArrow == other.backArrow
                && backDisc == other.backDisc;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.PHONE_STYLE, textScale, batteryPercent, backArrow, backDisc);
        }
    }

    public static final class AppOnPhone implements LinkMessage {
        public final long task;
        public final String app;
        public final String label;
        public final byte[] icon;

        public AppOnPhone(long task, String app, String label, byte[] icon) {
            this.task = task;
            this.app = app;
            this.label = label;
            this.icon = icon;
        }

        AppOnPhone(PayloadReader reader) throws LinkException {
            task = reader.u32("task");
            app = reader.string("app");
            label = reader.string("label");
            icon = reader.bytes("icon");
        }

        @Override public Type type() {
            return Type.APP_ON_PHONE;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(task, "task");
            writer.string(app, "app");
            writer.string(label, "label");
            writer.bytes(icon, "icon");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof AppOnPhone)) return false;
            AppOnPhone other = (AppOnPhone) object;
            return task == other.task
                && Objects.equals(app, other.app)
                && Objects.equals(label, other.label)
                && Arrays.equals(icon, other.icon);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.APP_ON_PHONE, task, app, label, Arrays.hashCode(icon));
        }
    }

    public static final class ListApps implements LinkMessage {
        public final long request;

        public ListApps(long request) {
            this.request = request;
        }

        ListApps(PayloadReader reader) throws LinkException {
            request = reader.u32("request");
        }

        @Override public Type type() {
            return Type.LIST_APPS;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(request, "request");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof ListApps)) return false;
            ListApps other = (ListApps) object;
            return request == other.request;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.LIST_APPS, request);
        }
    }

    public static final class AppEntry implements LinkMessage {
        public final long request;
        public final String component;
        public final long profile;
        public final String label;
        public final long iconHash;
        public final boolean paused;
        public final boolean work;

        public AppEntry(long request, String component, long profile, String label, long iconHash, boolean paused, boolean work) {
            this.request = request;
            this.component = component;
            this.profile = profile;
            this.label = label;
            this.iconHash = iconHash;
            this.paused = paused;
            this.work = work;
        }

        AppEntry(PayloadReader reader) throws LinkException {
            request = reader.u32("request");
            component = reader.string("component");
            profile = reader.u32("profile");
            label = reader.string("label");
            iconHash = reader.u32("iconHash");
            paused = reader.bool("paused");
            work = reader.bool("work");
        }

        @Override public Type type() {
            return Type.APP_ENTRY;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(request, "request");
            writer.string(component, "component");
            writer.u32(profile, "profile");
            writer.string(label, "label");
            writer.u32(iconHash, "iconHash");
            writer.bool(paused, "paused");
            writer.bool(work, "work");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof AppEntry)) return false;
            AppEntry other = (AppEntry) object;
            return request == other.request
                && Objects.equals(component, other.component)
                && profile == other.profile
                && Objects.equals(label, other.label)
                && iconHash == other.iconHash
                && paused == other.paused
                && work == other.work;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.APP_ENTRY, request, component, profile, label, iconHash, paused, work);
        }
    }

    public static final class AppList implements LinkMessage {
        public final long request;
        public final TaskOutcome outcome;
        public final int count;
        public final String detail;
        public final int iconCorner;

        public AppList(long request, TaskOutcome outcome, int count, String detail, int iconCorner) {
            this.request = request;
            this.outcome = outcome;
            this.count = count;
            this.detail = detail;
            this.iconCorner = iconCorner;
        }

        AppList(PayloadReader reader) throws LinkException {
            request = reader.u32("request");
            outcome = TaskOutcome.read(reader, "outcome");
            count = reader.u16("count");
            detail = reader.string("detail");
            iconCorner = reader.u16("iconCorner");
        }

        @Override public Type type() {
            return Type.APP_LIST;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(request, "request");
            writer.u8(outcome.value, "outcome");
            writer.u16(count, "count");
            writer.string(detail, "detail");
            writer.u16(iconCorner, "iconCorner");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof AppList)) return false;
            AppList other = (AppList) object;
            return request == other.request
                && Objects.equals(outcome, other.outcome)
                && count == other.count
                && Objects.equals(detail, other.detail)
                && iconCorner == other.iconCorner;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.APP_LIST, request, outcome, count, detail, iconCorner);
        }
    }

    public static final class AppsChanged implements LinkMessage {
        public AppsChanged() {
        }

        @Override public Type type() {
            return Type.APPS_CHANGED;
        }

        @Override public void write(PayloadWriter writer) {
        }

        @Override public boolean equals(Object object) {
            return object instanceof AppsChanged;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.APPS_CHANGED);
        }
    }

    public static final class GetAppIcon implements LinkMessage {
        public final long request;
        public final String component;
        public final long profile;

        public GetAppIcon(long request, String component, long profile) {
            this.request = request;
            this.component = component;
            this.profile = profile;
        }

        GetAppIcon(PayloadReader reader) throws LinkException {
            request = reader.u32("request");
            component = reader.string("component");
            profile = reader.u32("profile");
        }

        @Override public Type type() {
            return Type.GET_APP_ICON;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(request, "request");
            writer.string(component, "component");
            writer.u32(profile, "profile");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof GetAppIcon)) return false;
            GetAppIcon other = (GetAppIcon) object;
            return request == other.request
                && Objects.equals(component, other.component)
                && profile == other.profile;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.GET_APP_ICON, request, component, profile);
        }
    }

    public static final class AppIcon implements LinkMessage {
        public final long request;
        public final String component;
        public final long profile;
        public final byte[] png;
        public final long startColor;

        public AppIcon(long request, String component, long profile, byte[] png, long startColor) {
            this.request = request;
            this.component = component;
            this.profile = profile;
            this.png = png;
            this.startColor = startColor;
        }

        AppIcon(PayloadReader reader) throws LinkException {
            request = reader.u32("request");
            component = reader.string("component");
            profile = reader.u32("profile");
            png = reader.bytes("png");
            startColor = reader.u32("startColor");
        }

        @Override public Type type() {
            return Type.APP_ICON;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(request, "request");
            writer.string(component, "component");
            writer.u32(profile, "profile");
            writer.bytes(png, "png");
            writer.u32(startColor, "startColor");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof AppIcon)) return false;
            AppIcon other = (AppIcon) object;
            return request == other.request
                && Objects.equals(component, other.component)
                && profile == other.profile
                && Arrays.equals(png, other.png)
                && startColor == other.startColor;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.APP_ICON, request, component, profile, Arrays.hashCode(png), startColor);
        }
    }

    public static final class LaunchApp implements LinkMessage {
        public final long request;
        public final String component;
        public final long profile;

        public LaunchApp(long request, String component, long profile) {
            this.request = request;
            this.component = component;
            this.profile = profile;
        }

        LaunchApp(PayloadReader reader) throws LinkException {
            request = reader.u32("request");
            component = reader.string("component");
            profile = reader.u32("profile");
        }

        @Override public Type type() {
            return Type.LAUNCH_APP;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(request, "request");
            writer.string(component, "component");
            writer.u32(profile, "profile");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof LaunchApp)) return false;
            LaunchApp other = (LaunchApp) object;
            return request == other.request
                && Objects.equals(component, other.component)
                && profile == other.profile;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.LAUNCH_APP, request, component, profile);
        }
    }

    public static final class LaunchResult implements LinkMessage {
        public final long request;
        public final TaskOutcome outcome;
        public final String detail;

        public LaunchResult(long request, TaskOutcome outcome, String detail) {
            this.request = request;
            this.outcome = outcome;
            this.detail = detail;
        }

        LaunchResult(PayloadReader reader) throws LinkException {
            request = reader.u32("request");
            outcome = TaskOutcome.read(reader, "outcome");
            detail = reader.string("detail");
        }

        @Override public Type type() {
            return Type.LAUNCH_RESULT;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(request, "request");
            writer.u8(outcome.value, "outcome");
            writer.string(detail, "detail");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof LaunchResult)) return false;
            LaunchResult other = (LaunchResult) object;
            return request == other.request
                && Objects.equals(outcome, other.outcome)
                && Objects.equals(detail, other.detail);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.LAUNCH_RESULT, request, outcome, detail);
        }
    }

    public static final class GetWallpaper implements LinkMessage {
        public final long known;

        public GetWallpaper(long known) {
            this.known = known;
        }

        GetWallpaper(PayloadReader reader) throws LinkException {
            known = reader.u32("known");
        }

        @Override public Type type() {
            return Type.GET_WALLPAPER;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(known, "known");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof GetWallpaper)) return false;
            GetWallpaper other = (GetWallpaper) object;
            return known == other.known;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.GET_WALLPAPER, known);
        }
    }

    public static final class PhoneWallpaper implements LinkMessage {
        public final long number;
        public final boolean changed;
        public final byte[] jpeg;

        public PhoneWallpaper(long number, boolean changed, byte[] jpeg) {
            this.number = number;
            this.changed = changed;
            this.jpeg = jpeg;
        }

        PhoneWallpaper(PayloadReader reader) throws LinkException {
            number = reader.u32("number");
            changed = reader.bool("changed");
            jpeg = reader.bytes("jpeg");
        }

        @Override public Type type() {
            return Type.PHONE_WALLPAPER;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(number, "number");
            writer.bool(changed, "changed");
            writer.bytes(jpeg, "jpeg");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof PhoneWallpaper)) return false;
            PhoneWallpaper other = (PhoneWallpaper) object;
            return number == other.number
                && changed == other.changed
                && Arrays.equals(jpeg, other.jpeg);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.PHONE_WALLPAPER, number, changed, Arrays.hashCode(jpeg));
        }
    }

    public static final class CheckUninstall implements LinkMessage {
        public final long request;
        public final String component;
        public final long profile;

        public CheckUninstall(long request, String component, long profile) {
            this.request = request;
            this.component = component;
            this.profile = profile;
        }

        CheckUninstall(PayloadReader reader) throws LinkException {
            request = reader.u32("request");
            component = reader.string("component");
            profile = reader.u32("profile");
        }

        @Override public Type type() {
            return Type.CHECK_UNINSTALL;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(request, "request");
            writer.string(component, "component");
            writer.u32(profile, "profile");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof CheckUninstall)) return false;
            CheckUninstall other = (CheckUninstall) object;
            return request == other.request
                && Objects.equals(component, other.component)
                && profile == other.profile;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.CHECK_UNINSTALL, request, component, profile);
        }
    }

    public static final class UninstallApp implements LinkMessage {
        public final long request;
        public final String component;
        public final long profile;

        public UninstallApp(long request, String component, long profile) {
            this.request = request;
            this.component = component;
            this.profile = profile;
        }

        UninstallApp(PayloadReader reader) throws LinkException {
            request = reader.u32("request");
            component = reader.string("component");
            profile = reader.u32("profile");
        }

        @Override public Type type() {
            return Type.UNINSTALL_APP;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(request, "request");
            writer.string(component, "component");
            writer.u32(profile, "profile");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof UninstallApp)) return false;
            UninstallApp other = (UninstallApp) object;
            return request == other.request
                && Objects.equals(component, other.component)
                && profile == other.profile;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.UNINSTALL_APP, request, component, profile);
        }
    }

    public static final class UninstallResult implements LinkMessage {
        public final long request;
        public final TaskOutcome outcome;
        public final String detail;

        public UninstallResult(long request, TaskOutcome outcome, String detail) {
            this.request = request;
            this.outcome = outcome;
            this.detail = detail;
        }

        UninstallResult(PayloadReader reader) throws LinkException {
            request = reader.u32("request");
            outcome = TaskOutcome.read(reader, "outcome");
            detail = reader.string("detail");
        }

        @Override public Type type() {
            return Type.UNINSTALL_RESULT;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(request, "request");
            writer.u8(outcome.value, "outcome");
            writer.string(detail, "detail");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof UninstallResult)) return false;
            UninstallResult other = (UninstallResult) object;
            return request == other.request
                && Objects.equals(outcome, other.outcome)
                && Objects.equals(detail, other.detail);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.UNINSTALL_RESULT, request, outcome, detail);
        }
    }

    public static final class ConfirmOnPhone implements LinkMessage {
        public final boolean asks;

        public ConfirmOnPhone(boolean asks) {
            this.asks = asks;
        }

        ConfirmOnPhone(PayloadReader reader) throws LinkException {
            asks = reader.bool("asks");
        }

        @Override public Type type() {
            return Type.CONFIRM_ON_PHONE;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.bool(asks, "asks");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof ConfirmOnPhone)) return false;
            ConfirmOnPhone other = (ConfirmOnPhone) object;
            return asks == other.asks;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.CONFIRM_ON_PHONE, asks);
        }
    }

    public static final class TouchpadScroll implements LinkMessage {
        public final TouchpadAction action;
        public final int x;
        public final int y;
        public final int width;
        public final int height;
        public final long dx;
        public final long dy;
        public final long timeMs;

        public TouchpadScroll(TouchpadAction action, int x, int y, int width, int height, long dx, long dy, long timeMs) {
            this.action = action;
            this.x = x;
            this.y = y;
            this.width = width;
            this.height = height;
            this.dx = dx;
            this.dy = dy;
            this.timeMs = timeMs;
        }

        TouchpadScroll(PayloadReader reader) throws LinkException {
            action = TouchpadAction.read(reader, "action");
            x = reader.u16("x");
            y = reader.u16("y");
            width = reader.u16("width");
            height = reader.u16("height");
            dx = reader.u32("dx");
            dy = reader.u32("dy");
            timeMs = reader.u64("timeMs");
        }

        @Override public Type type() {
            return Type.TOUCHPAD_SCROLL;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u8(action.value, "action");
            writer.u16(x, "x");
            writer.u16(y, "y");
            writer.u16(width, "width");
            writer.u16(height, "height");
            writer.u32(dx, "dx");
            writer.u32(dy, "dy");
            writer.u64(timeMs, "timeMs");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof TouchpadScroll)) return false;
            TouchpadScroll other = (TouchpadScroll) object;
            return Objects.equals(action, other.action)
                && x == other.x
                && y == other.y
                && width == other.width
                && height == other.height
                && dx == other.dx
                && dy == other.dy
                && timeMs == other.timeMs;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.TOUCHPAD_SCROLL, action, x, y, width, height, dx, dy, timeMs);
        }
    }

    public static final class TouchPair implements LinkMessage {
        public final TouchpadAction action;
        public final int x0;
        public final int y0;
        public final int x1;
        public final int y1;
        public final int width;
        public final int height;
        public final long timeMs;

        public TouchPair(TouchpadAction action, int x0, int y0, int x1, int y1, int width, int height, long timeMs) {
            this.action = action;
            this.x0 = x0;
            this.y0 = y0;
            this.x1 = x1;
            this.y1 = y1;
            this.width = width;
            this.height = height;
            this.timeMs = timeMs;
        }

        TouchPair(PayloadReader reader) throws LinkException {
            action = TouchpadAction.read(reader, "action");
            x0 = reader.u16("x0");
            y0 = reader.u16("y0");
            x1 = reader.u16("x1");
            y1 = reader.u16("y1");
            width = reader.u16("width");
            height = reader.u16("height");
            timeMs = reader.u64("timeMs");
        }

        @Override public Type type() {
            return Type.TOUCH_PAIR;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u8(action.value, "action");
            writer.u16(x0, "x0");
            writer.u16(y0, "y0");
            writer.u16(x1, "x1");
            writer.u16(y1, "y1");
            writer.u16(width, "width");
            writer.u16(height, "height");
            writer.u64(timeMs, "timeMs");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof TouchPair)) return false;
            TouchPair other = (TouchPair) object;
            return Objects.equals(action, other.action)
                && x0 == other.x0
                && y0 == other.y0
                && x1 == other.x1
                && y1 == other.y1
                && width == other.width
                && height == other.height
                && timeMs == other.timeMs;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.TOUCH_PAIR, action, x0, y0, x1, y1, width, height, timeMs);
        }
    }

    public static final class EditText implements LinkMessage {
        public final long sequence;
        public final TextAction action;
        public final int before;
        public final int length;
        public final String text;
        public final int caret;

        public EditText(long sequence, TextAction action, int before, int length, String text, int caret) {
            this.sequence = sequence;
            this.action = action;
            this.before = before;
            this.length = length;
            this.text = text;
            this.caret = caret;
        }

        EditText(PayloadReader reader) throws LinkException {
            sequence = reader.u32("sequence");
            action = TextAction.read(reader, "action");
            before = reader.u16("before");
            length = reader.u16("length");
            text = reader.string("text");
            caret = reader.u16("caret");
        }

        @Override public Type type() {
            return Type.EDIT_TEXT;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(sequence, "sequence");
            writer.u8(action.value, "action");
            writer.u16(before, "before");
            writer.u16(length, "length");
            writer.string(text, "text");
            writer.u16(caret, "caret");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof EditText)) return false;
            EditText other = (EditText) object;
            return sequence == other.sequence
                && Objects.equals(action, other.action)
                && before == other.before
                && length == other.length
                && Objects.equals(text, other.text)
                && caret == other.caret;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.EDIT_TEXT, sequence, action, before, length, text, caret);
        }
    }

    public static final class PressKey implements LinkMessage {
        public final long sequence;
        public final int key;
        public final long modifiers;

        public PressKey(long sequence, int key, long modifiers) {
            this.sequence = sequence;
            this.key = key;
            this.modifiers = modifiers;
        }

        PressKey(PayloadReader reader) throws LinkException {
            sequence = reader.u32("sequence");
            key = reader.u16("key");
            modifiers = reader.u32("modifiers");
        }

        @Override public Type type() {
            return Type.PRESS_KEY;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(sequence, "sequence");
            writer.u16(key, "key");
            writer.u32(modifiers, "modifiers");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof PressKey)) return false;
            PressKey other = (PressKey) object;
            return sequence == other.sequence
                && key == other.key
                && modifiers == other.modifiers;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.PRESS_KEY, sequence, key, modifiers);
        }
    }

    public static final class TextField implements LinkMessage {
        public final long field;
        public final TextKind kind;
        public final long sequence;
        public final String text;
        public final int selectionStart;
        public final int selectionEnd;
        public final boolean marked;

        public TextField(long field, TextKind kind, long sequence, String text, int selectionStart, int selectionEnd, boolean marked) {
            this.field = field;
            this.kind = kind;
            this.sequence = sequence;
            this.text = text;
            this.selectionStart = selectionStart;
            this.selectionEnd = selectionEnd;
            this.marked = marked;
        }

        TextField(PayloadReader reader) throws LinkException {
            field = reader.u32("field");
            kind = TextKind.read(reader, "kind");
            sequence = reader.u32("sequence");
            text = reader.string("text");
            selectionStart = reader.u16("selectionStart");
            selectionEnd = reader.u16("selectionEnd");
            marked = reader.bool("marked");
        }

        @Override public Type type() {
            return Type.TEXT_FIELD;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(field, "field");
            writer.u8(kind.value, "kind");
            writer.u32(sequence, "sequence");
            writer.string(text, "text");
            writer.u16(selectionStart, "selectionStart");
            writer.u16(selectionEnd, "selectionEnd");
            writer.bool(marked, "marked");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof TextField)) return false;
            TextField other = (TextField) object;
            return field == other.field
                && Objects.equals(kind, other.kind)
                && sequence == other.sequence
                && Objects.equals(text, other.text)
                && selectionStart == other.selectionStart
                && selectionEnd == other.selectionEnd
                && marked == other.marked;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.TEXT_FIELD, field, kind, sequence, text, selectionStart, selectionEnd, marked);
        }
    }

    public static final class TextCaret implements LinkMessage {
        public final long field;
        public final int x;
        public final int top;
        public final int bottom;

        public TextCaret(long field, int x, int top, int bottom) {
            this.field = field;
            this.x = x;
            this.top = top;
            this.bottom = bottom;
        }

        TextCaret(PayloadReader reader) throws LinkException {
            field = reader.u32("field");
            x = reader.u16("x");
            top = reader.u16("top");
            bottom = reader.u16("bottom");
        }

        @Override public Type type() {
            return Type.TEXT_CARET;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(field, "field");
            writer.u16(x, "x");
            writer.u16(top, "top");
            writer.u16(bottom, "bottom");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof TextCaret)) return false;
            TextCaret other = (TextCaret) object;
            return field == other.field
                && x == other.x
                && top == other.top
                && bottom == other.bottom;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.TEXT_CARET, field, x, top, bottom);
        }
    }

    public static final class HardKeyboard implements LinkMessage {
        public final boolean ready;

        public HardKeyboard(boolean ready) {
            this.ready = ready;
        }

        HardKeyboard(PayloadReader reader) throws LinkException {
            ready = reader.bool("ready");
        }

        @Override public Type type() {
            return Type.HARD_KEYBOARD;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.bool(ready, "ready");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof HardKeyboard)) return false;
            HardKeyboard other = (HardKeyboard) object;
            return ready == other.ready;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.HARD_KEYBOARD, ready);
        }
    }

    public static final class HardKeys implements LinkMessage {
        public final int modifiers;
        public final boolean capsLock;
        public final byte[] keys;

        public HardKeys(int modifiers, boolean capsLock, byte[] keys) {
            this.modifiers = modifiers;
            this.capsLock = capsLock;
            this.keys = keys;
        }

        HardKeys(PayloadReader reader) throws LinkException {
            modifiers = reader.u8("modifiers");
            capsLock = reader.bool("capsLock");
            keys = reader.bytes("keys");
        }

        @Override public Type type() {
            return Type.HARD_KEYS;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u8(modifiers, "modifiers");
            writer.bool(capsLock, "capsLock");
            writer.bytes(keys, "keys");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof HardKeys)) return false;
            HardKeys other = (HardKeys) object;
            return modifiers == other.modifiers
                && capsLock == other.capsLock
                && Arrays.equals(keys, other.keys);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.HARD_KEYS, modifiers, capsLock, Arrays.hashCode(keys));
        }
    }

    public static final class BackGesture implements LinkMessage {
        public final TouchpadAction action;
        public final boolean fromLeft;
        public final int x;
        public final int y;
        public final int progress;
        public final boolean goesBack;

        public BackGesture(TouchpadAction action, boolean fromLeft, int x, int y, int progress, boolean goesBack) {
            this.action = action;
            this.fromLeft = fromLeft;
            this.x = x;
            this.y = y;
            this.progress = progress;
            this.goesBack = goesBack;
        }

        BackGesture(PayloadReader reader) throws LinkException {
            action = TouchpadAction.read(reader, "action");
            fromLeft = reader.bool("fromLeft");
            x = reader.u16("x");
            y = reader.u16("y");
            progress = reader.u16("progress");
            goesBack = reader.bool("goesBack");
        }

        @Override public Type type() {
            return Type.BACK_GESTURE;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u8(action.value, "action");
            writer.bool(fromLeft, "fromLeft");
            writer.u16(x, "x");
            writer.u16(y, "y");
            writer.u16(progress, "progress");
            writer.bool(goesBack, "goesBack");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof BackGesture)) return false;
            BackGesture other = (BackGesture) object;
            return Objects.equals(action, other.action)
                && fromLeft == other.fromLeft
                && x == other.x
                && y == other.y
                && progress == other.progress
                && goesBack == other.goesBack;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.BACK_GESTURE, action, fromLeft, x, y, progress, goesBack);
        }
    }

    public static final class AppDepth implements LinkMessage {
        public final long task;
        public final int screens;

        public AppDepth(long task, int screens) {
            this.task = task;
            this.screens = screens;
        }

        AppDepth(PayloadReader reader) throws LinkException {
            task = reader.u32("task");
            screens = reader.u16("screens");
        }

        @Override public Type type() {
            return Type.APP_DEPTH;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(task, "task");
            writer.u16(screens, "screens");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof AppDepth)) return false;
            AppDepth other = (AppDepth) object;
            return task == other.task
                && screens == other.screens;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.APP_DEPTH, task, screens);
        }
    }

    public static final class BackTarget implements LinkMessage {
        public final long task;
        public final boolean previousScreen;

        public BackTarget(long task, boolean previousScreen) {
            this.task = task;
            this.previousScreen = previousScreen;
        }

        BackTarget(PayloadReader reader) throws LinkException {
            task = reader.u32("task");
            previousScreen = reader.bool("previousScreen");
        }

        @Override public Type type() {
            return Type.BACK_TARGET;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(task, "task");
            writer.bool(previousScreen, "previousScreen");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof BackTarget)) return false;
            BackTarget other = (BackTarget) object;
            return task == other.task
                && previousScreen == other.previousScreen;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.BACK_TARGET, task, previousScreen);
        }
    }

    public static final class ShareFile implements LinkMessage {
        public final UUID file;
        public final String name;
        public final String mime;
        public final long size;

        public ShareFile(UUID file, String name, String mime, long size) {
            this.file = file;
            this.name = name;
            this.mime = mime;
            this.size = size;
        }

        ShareFile(PayloadReader reader) throws LinkException {
            file = reader.id("file");
            name = reader.string("name");
            mime = reader.string("mime");
            size = reader.u64("size");
        }

        @Override public Type type() {
            return Type.SHARE_FILE;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.id(file, "file");
            writer.string(name, "name");
            writer.string(mime, "mime");
            writer.u64(size, "size");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof ShareFile)) return false;
            ShareFile other = (ShareFile) object;
            return Objects.equals(file, other.file)
                && Objects.equals(name, other.name)
                && Objects.equals(mime, other.mime)
                && size == other.size;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.SHARE_FILE, file, name, mime, size);
        }
    }

    public static final class PrepareDrag implements LinkMessage {
        public final long drag;
        public final long display;
        public final int files;

        public PrepareDrag(long drag, long display, int files) {
            this.drag = drag;
            this.display = display;
            this.files = files;
        }

        PrepareDrag(PayloadReader reader) throws LinkException {
            drag = reader.u32("drag");
            display = reader.u32("display");
            files = reader.u8("files");
        }

        @Override public Type type() {
            return Type.PREPARE_DRAG;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(drag, "drag");
            writer.u32(display, "display");
            writer.u8(files, "files");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof PrepareDrag)) return false;
            PrepareDrag other = (PrepareDrag) object;
            return drag == other.drag
                && display == other.display
                && files == other.files;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.PREPARE_DRAG, drag, display, files);
        }
    }

    public static final class DragState implements LinkMessage {
        public final long drag;
        public final DragStep step;

        public DragState(long drag, DragStep step) {
            this.drag = drag;
            this.step = step;
        }

        DragState(PayloadReader reader) throws LinkException {
            drag = reader.u32("drag");
            step = DragStep.read(reader, "step");
        }

        @Override public Type type() {
            return Type.DRAG_STATE;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(drag, "drag");
            writer.u8(step.value, "step");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof DragState)) return false;
            DragState other = (DragState) object;
            return drag == other.drag
                && Objects.equals(step, other.step);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.DRAG_STATE, drag, step);
        }
    }

    public static final class WantFile implements LinkMessage {
        public final UUID file;

        public WantFile(UUID file) {
            this.file = file;
        }

        WantFile(PayloadReader reader) throws LinkException {
            file = reader.id("file");
        }

        @Override public Type type() {
            return Type.WANT_FILE;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.id(file, "file");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof WantFile)) return false;
            WantFile other = (WantFile) object;
            return Objects.equals(file, other.file);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.WANT_FILE, file);
        }
    }

    public static final class FileUnavailable implements LinkMessage {
        public final UUID file;

        public FileUnavailable(UUID file) {
            this.file = file;
        }

        FileUnavailable(PayloadReader reader) throws LinkException {
            file = reader.id("file");
        }

        @Override public Type type() {
            return Type.FILE_UNAVAILABLE;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.id(file, "file");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof FileUnavailable)) return false;
            FileUnavailable other = (FileUnavailable) object;
            return Objects.equals(file, other.file);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.FILE_UNAVAILABLE, file);
        }
    }

    public static final class PhoneDrag implements LinkMessage {
        public final long display;
        public final boolean active;

        public PhoneDrag(long display, boolean active) {
            this.display = display;
            this.active = active;
        }

        PhoneDrag(PayloadReader reader) throws LinkException {
            display = reader.u32("display");
            active = reader.bool("active");
        }

        @Override public Type type() {
            return Type.PHONE_DRAG;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(display, "display");
            writer.bool(active, "active");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof PhoneDrag)) return false;
            PhoneDrag other = (PhoneDrag) object;
            return display == other.display
                && active == other.active;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.PHONE_DRAG, display, active);
        }
    }

    public static final class PhoneItem implements LinkMessage {
        public final UUID file;
        public final String name;
        public final String mime;
        public final long size;

        public PhoneItem(UUID file, String name, String mime, long size) {
            this.file = file;
            this.name = name;
            this.mime = mime;
            this.size = size;
        }

        PhoneItem(PayloadReader reader) throws LinkException {
            file = reader.id("file");
            name = reader.string("name");
            mime = reader.string("mime");
            size = reader.u64("size");
        }

        @Override public Type type() {
            return Type.PHONE_ITEM;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.id(file, "file");
            writer.string(name, "name");
            writer.string(mime, "mime");
            writer.u64(size, "size");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof PhoneItem)) return false;
            PhoneItem other = (PhoneItem) object;
            return Objects.equals(file, other.file)
                && Objects.equals(name, other.name)
                && Objects.equals(mime, other.mime)
                && size == other.size;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.PHONE_ITEM, file, name, mime, size);
        }
    }

    public static final class PhoneDragTaken implements LinkMessage {
        public final long display;
        public final int files;
        public final byte[] text;

        public PhoneDragTaken(long display, int files, byte[] text) {
            this.display = display;
            this.files = files;
            this.text = text;
        }

        PhoneDragTaken(PayloadReader reader) throws LinkException {
            display = reader.u32("display");
            files = reader.u8("files");
            text = reader.bytes("text");
        }

        @Override public Type type() {
            return Type.PHONE_DRAG_TAKEN;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(display, "display");
            writer.u8(files, "files");
            writer.bytes(text, "text");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof PhoneDragTaken)) return false;
            PhoneDragTaken other = (PhoneDragTaken) object;
            return display == other.display
                && files == other.files
                && Arrays.equals(text, other.text);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.PHONE_DRAG_TAKEN, display, files, Arrays.hashCode(text));
        }
    }

    public static final class ListRecents implements LinkMessage {
        public final long request;
        public final int most;

        public ListRecents(long request, int most) {
            this.request = request;
            this.most = most;
        }

        ListRecents(PayloadReader reader) throws LinkException {
            request = reader.u32("request");
            most = reader.u8("most");
        }

        @Override public Type type() {
            return Type.LIST_RECENTS;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(request, "request");
            writer.u8(most, "most");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof ListRecents)) return false;
            ListRecents other = (ListRecents) object;
            return request == other.request
                && most == other.most;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.LIST_RECENTS, request, most);
        }
    }

    public static final class RecentFile implements LinkMessage {
        public final long request;
        public final UUID file;
        public final String name;
        public final String mime;
        public final long size;
        public final long modifiedMs;

        public RecentFile(long request, UUID file, String name, String mime, long size, long modifiedMs) {
            this.request = request;
            this.file = file;
            this.name = name;
            this.mime = mime;
            this.size = size;
            this.modifiedMs = modifiedMs;
        }

        RecentFile(PayloadReader reader) throws LinkException {
            request = reader.u32("request");
            file = reader.id("file");
            name = reader.string("name");
            mime = reader.string("mime");
            size = reader.u64("size");
            modifiedMs = reader.u64("modifiedMs");
        }

        @Override public Type type() {
            return Type.RECENT_FILE;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(request, "request");
            writer.id(file, "file");
            writer.string(name, "name");
            writer.string(mime, "mime");
            writer.u64(size, "size");
            writer.u64(modifiedMs, "modifiedMs");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof RecentFile)) return false;
            RecentFile other = (RecentFile) object;
            return request == other.request
                && Objects.equals(file, other.file)
                && Objects.equals(name, other.name)
                && Objects.equals(mime, other.mime)
                && size == other.size
                && modifiedMs == other.modifiedMs;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.RECENT_FILE, request, file, name, mime, size, modifiedMs);
        }
    }

    public static final class RecentList implements LinkMessage {
        public final long request;
        public final TaskOutcome outcome;
        public final int count;
        public final String detail;

        public RecentList(long request, TaskOutcome outcome, int count, String detail) {
            this.request = request;
            this.outcome = outcome;
            this.count = count;
            this.detail = detail;
        }

        RecentList(PayloadReader reader) throws LinkException {
            request = reader.u32("request");
            outcome = TaskOutcome.read(reader, "outcome");
            count = reader.u8("count");
            detail = reader.string("detail");
        }

        @Override public Type type() {
            return Type.RECENT_LIST;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(request, "request");
            writer.u8(outcome.value, "outcome");
            writer.u8(count, "count");
            writer.string(detail, "detail");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof RecentList)) return false;
            RecentList other = (RecentList) object;
            return request == other.request
                && Objects.equals(outcome, other.outcome)
                && count == other.count
                && Objects.equals(detail, other.detail);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.RECENT_LIST, request, outcome, count, detail);
        }
    }

    public static final class GetThumbnail implements LinkMessage {
        public final long request;
        public final UUID file;

        public GetThumbnail(long request, UUID file) {
            this.request = request;
            this.file = file;
        }

        GetThumbnail(PayloadReader reader) throws LinkException {
            request = reader.u32("request");
            file = reader.id("file");
        }

        @Override public Type type() {
            return Type.GET_THUMBNAIL;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(request, "request");
            writer.id(file, "file");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof GetThumbnail)) return false;
            GetThumbnail other = (GetThumbnail) object;
            return request == other.request
                && Objects.equals(file, other.file);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.GET_THUMBNAIL, request, file);
        }
    }

    public static final class Thumbnail implements LinkMessage {
        public final long request;
        public final byte[] jpeg;

        public Thumbnail(long request, byte[] jpeg) {
            this.request = request;
            this.jpeg = jpeg;
        }

        Thumbnail(PayloadReader reader) throws LinkException {
            request = reader.u32("request");
            jpeg = reader.bytes("jpeg");
        }

        @Override public Type type() {
            return Type.THUMBNAIL;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(request, "request");
            writer.bytes(jpeg, "jpeg");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof Thumbnail)) return false;
            Thumbnail other = (Thumbnail) object;
            return request == other.request
                && Arrays.equals(jpeg, other.jpeg);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.THUMBNAIL, request, Arrays.hashCode(jpeg));
        }
    }

    public static final class WatchClipboard implements LinkMessage {
        public final boolean on;

        public WatchClipboard(boolean on) {
            this.on = on;
        }

        WatchClipboard(PayloadReader reader) throws LinkException {
            on = reader.bool("on");
        }

        @Override public Type type() {
            return Type.WATCH_CLIPBOARD;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.bool(on, "on");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof WatchClipboard)) return false;
            WatchClipboard other = (WatchClipboard) object;
            return on == other.on;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.WATCH_CLIPBOARD, on);
        }
    }

    public static final class SetClipboard implements LinkMessage {
        public final byte[] text;
        public final byte[] html;
        public final int files;

        public SetClipboard(byte[] text, byte[] html, int files) {
            this.text = text;
            this.html = html;
            this.files = files;
        }

        SetClipboard(PayloadReader reader) throws LinkException {
            text = reader.bytes("text");
            html = reader.bytes("html");
            files = reader.u8("files");
        }

        @Override public Type type() {
            return Type.SET_CLIPBOARD;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.bytes(text, "text");
            writer.bytes(html, "html");
            writer.u8(files, "files");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof SetClipboard)) return false;
            SetClipboard other = (SetClipboard) object;
            return Arrays.equals(text, other.text)
                && Arrays.equals(html, other.html)
                && files == other.files;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.SET_CLIPBOARD, Arrays.hashCode(text), Arrays.hashCode(html), files);
        }
    }

    public static final class PhoneClipboard implements LinkMessage {
        public final byte[] text;
        public final byte[] html;
        public final int files;

        public PhoneClipboard(byte[] text, byte[] html, int files) {
            this.text = text;
            this.html = html;
            this.files = files;
        }

        PhoneClipboard(PayloadReader reader) throws LinkException {
            text = reader.bytes("text");
            html = reader.bytes("html");
            files = reader.u8("files");
        }

        @Override public Type type() {
            return Type.PHONE_CLIPBOARD;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.bytes(text, "text");
            writer.bytes(html, "html");
            writer.u8(files, "files");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof PhoneClipboard)) return false;
            PhoneClipboard other = (PhoneClipboard) object;
            return Arrays.equals(text, other.text)
                && Arrays.equals(html, other.html)
                && files == other.files;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.PHONE_CLIPBOARD, Arrays.hashCode(text), Arrays.hashCode(html), files);
        }
    }

    public static final class ShowProgress implements LinkMessage {
        public final String title;
        public final boolean toPhone;
        public final long done;
        public final long total;

        public ShowProgress(String title, boolean toPhone, long done, long total) {
            this.title = title;
            this.toPhone = toPhone;
            this.done = done;
            this.total = total;
        }

        ShowProgress(PayloadReader reader) throws LinkException {
            title = reader.string("title");
            toPhone = reader.bool("toPhone");
            done = reader.u64("done");
            total = reader.u64("total");
        }

        @Override public Type type() {
            return Type.SHOW_PROGRESS;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.string(title, "title");
            writer.bool(toPhone, "toPhone");
            writer.u64(done, "done");
            writer.u64(total, "total");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof ShowProgress)) return false;
            ShowProgress other = (ShowProgress) object;
            return Objects.equals(title, other.title)
                && toPhone == other.toPhone
                && done == other.done
                && total == other.total;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.SHOW_PROGRESS, title, toPhone, done, total);
        }
    }

    public static final class ShowSaved implements LinkMessage {
        public final long display;
        public final String name;
        public final String mime;
        public final boolean share;

        public ShowSaved(long display, String name, String mime, boolean share) {
            this.display = display;
            this.name = name;
            this.mime = mime;
            this.share = share;
        }

        ShowSaved(PayloadReader reader) throws LinkException {
            display = reader.u32("display");
            name = reader.string("name");
            mime = reader.string("mime");
            share = reader.bool("share");
        }

        @Override public Type type() {
            return Type.SHOW_SAVED;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(display, "display");
            writer.string(name, "name");
            writer.string(mime, "mime");
            writer.bool(share, "share");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof ShowSaved)) return false;
            ShowSaved other = (ShowSaved) object;
            return display == other.display
                && Objects.equals(name, other.name)
                && Objects.equals(mime, other.mime)
                && share == other.share;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.SHOW_SAVED, display, name, mime, share);
        }
    }

    public static final class ShowDownloads implements LinkMessage {
        public final long display;

        public ShowDownloads(long display) {
            this.display = display;
        }

        ShowDownloads(PayloadReader reader) throws LinkException {
            display = reader.u32("display");
        }

        @Override public Type type() {
            return Type.SHOW_DOWNLOADS;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(display, "display");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof ShowDownloads)) return false;
            ShowDownloads other = (ShowDownloads) object;
            return display == other.display;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.SHOW_DOWNLOADS, display);
        }
    }

    public static final class GetQuickSettings implements LinkMessage {
        public GetQuickSettings() {
        }

        @Override public Type type() {
            return Type.GET_QUICK_SETTINGS;
        }

        @Override public void write(PayloadWriter writer) {
        }

        @Override public boolean equals(Object object) {
            return object instanceof GetQuickSettings;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.GET_QUICK_SETTINGS);
        }
    }

    public static final class QuickSettingsState implements LinkMessage {
        public final int wifi;
        public final int bluetooth;
        public final int doNotDisturb;
        public final int flashlight;
        public final int brightness;
        public final int volume;

        public QuickSettingsState(int wifi, int bluetooth, int doNotDisturb, int flashlight, int brightness, int volume) {
            this.wifi = wifi;
            this.bluetooth = bluetooth;
            this.doNotDisturb = doNotDisturb;
            this.flashlight = flashlight;
            this.brightness = brightness;
            this.volume = volume;
        }

        QuickSettingsState(PayloadReader reader) throws LinkException {
            wifi = reader.u8("wifi");
            bluetooth = reader.u8("bluetooth");
            doNotDisturb = reader.u8("doNotDisturb");
            flashlight = reader.u8("flashlight");
            brightness = reader.u8("brightness");
            volume = reader.u8("volume");
        }

        @Override public Type type() {
            return Type.QUICK_SETTINGS_STATE;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u8(wifi, "wifi");
            writer.u8(bluetooth, "bluetooth");
            writer.u8(doNotDisturb, "doNotDisturb");
            writer.u8(flashlight, "flashlight");
            writer.u8(brightness, "brightness");
            writer.u8(volume, "volume");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof QuickSettingsState)) return false;
            QuickSettingsState other = (QuickSettingsState) object;
            return wifi == other.wifi
                && bluetooth == other.bluetooth
                && doNotDisturb == other.doNotDisturb
                && flashlight == other.flashlight
                && brightness == other.brightness
                && volume == other.volume;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.QUICK_SETTINGS_STATE, wifi, bluetooth, doNotDisturb, flashlight, brightness, volume);
        }
    }

    public static final class SetQuickSetting implements LinkMessage {
        public final QuickControl control;
        public final int value;

        public SetQuickSetting(QuickControl control, int value) {
            this.control = control;
            this.value = value;
        }

        SetQuickSetting(PayloadReader reader) throws LinkException {
            control = QuickControl.read(reader, "control");
            value = reader.u8("value");
        }

        @Override public Type type() {
            return Type.SET_QUICK_SETTING;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u8(control.value, "control");
            writer.u8(value, "value");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof SetQuickSetting)) return false;
            SetQuickSetting other = (SetQuickSetting) object;
            return Objects.equals(control, other.control)
                && value == other.value;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.SET_QUICK_SETTING, control, value);
        }
    }

    public static final class WatchContinuity implements LinkMessage {
        public final boolean on;

        public WatchContinuity(boolean on) {
            this.on = on;
        }

        WatchContinuity(PayloadReader reader) throws LinkException {
            on = reader.bool("on");
        }

        @Override public Type type() {
            return Type.WATCH_CONTINUITY;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.bool(on, "on");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof WatchContinuity)) return false;
            WatchContinuity other = (WatchContinuity) object;
            return on == other.on;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.WATCH_CONTINUITY, on);
        }
    }

    public static final class PhoneNotification implements LinkMessage {
        public final String key;
        public final String app;
        public final String appLabel;
        public final String title;
        public final String text;
        public final long timestampMs;
        public final NotificationKind kind;
        public final boolean clearable;
        public final String replyLabel;
        public final String actions;
        public final String liveStatus;
        public final int progress;
        public final long chronometerEndMs;
        public final long accentColor;
        public final byte[] icon;
        public final boolean redacted;
        public final boolean quiet;

        public PhoneNotification(String key, String app, String appLabel, String title, String text, long timestampMs, NotificationKind kind, boolean clearable, String replyLabel, String actions, String liveStatus, int progress, long chronometerEndMs, long accentColor, byte[] icon, boolean redacted, boolean quiet) {
            this.key = key;
            this.app = app;
            this.appLabel = appLabel;
            this.title = title;
            this.text = text;
            this.timestampMs = timestampMs;
            this.kind = kind;
            this.clearable = clearable;
            this.replyLabel = replyLabel;
            this.actions = actions;
            this.liveStatus = liveStatus;
            this.progress = progress;
            this.chronometerEndMs = chronometerEndMs;
            this.accentColor = accentColor;
            this.icon = icon;
            this.redacted = redacted;
            this.quiet = quiet;
        }

        PhoneNotification(PayloadReader reader) throws LinkException {
            key = reader.string("key");
            app = reader.string("app");
            appLabel = reader.string("appLabel");
            title = reader.string("title");
            text = reader.string("text");
            timestampMs = reader.u64("timestampMs");
            kind = NotificationKind.read(reader, "kind");
            clearable = reader.bool("clearable");
            replyLabel = reader.string("replyLabel");
            actions = reader.string("actions");
            liveStatus = reader.string("liveStatus");
            progress = reader.u8("progress");
            chronometerEndMs = reader.u64("chronometerEndMs");
            accentColor = reader.u32("accentColor");
            icon = reader.bytes("icon");
            redacted = reader.bool("redacted");
            quiet = reader.bool("quiet");
        }

        @Override public Type type() {
            return Type.PHONE_NOTIFICATION;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.string(key, "key");
            writer.string(app, "app");
            writer.string(appLabel, "appLabel");
            writer.string(title, "title");
            writer.string(text, "text");
            writer.u64(timestampMs, "timestampMs");
            writer.u8(kind.value, "kind");
            writer.bool(clearable, "clearable");
            writer.string(replyLabel, "replyLabel");
            writer.string(actions, "actions");
            writer.string(liveStatus, "liveStatus");
            writer.u8(progress, "progress");
            writer.u64(chronometerEndMs, "chronometerEndMs");
            writer.u32(accentColor, "accentColor");
            writer.bytes(icon, "icon");
            writer.bool(redacted, "redacted");
            writer.bool(quiet, "quiet");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof PhoneNotification)) return false;
            PhoneNotification other = (PhoneNotification) object;
            return Objects.equals(key, other.key)
                && Objects.equals(app, other.app)
                && Objects.equals(appLabel, other.appLabel)
                && Objects.equals(title, other.title)
                && Objects.equals(text, other.text)
                && timestampMs == other.timestampMs
                && Objects.equals(kind, other.kind)
                && clearable == other.clearable
                && Objects.equals(replyLabel, other.replyLabel)
                && Objects.equals(actions, other.actions)
                && Objects.equals(liveStatus, other.liveStatus)
                && progress == other.progress
                && chronometerEndMs == other.chronometerEndMs
                && accentColor == other.accentColor
                && Arrays.equals(icon, other.icon)
                && redacted == other.redacted
                && quiet == other.quiet;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.PHONE_NOTIFICATION, key, app, appLabel, title, text, timestampMs, kind, clearable, replyLabel, actions, liveStatus, progress, chronometerEndMs, accentColor, Arrays.hashCode(icon), redacted, quiet);
        }
    }

    public static final class NotificationRemoved implements LinkMessage {
        public final String key;

        public NotificationRemoved(String key) {
            this.key = key;
        }

        NotificationRemoved(PayloadReader reader) throws LinkException {
            key = reader.string("key");
        }

        @Override public Type type() {
            return Type.NOTIFICATION_REMOVED;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.string(key, "key");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof NotificationRemoved)) return false;
            NotificationRemoved other = (NotificationRemoved) object;
            return Objects.equals(key, other.key);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.NOTIFICATION_REMOVED, key);
        }
    }

    public static final class NotificationReply implements LinkMessage {
        public final String key;
        public final String text;

        public NotificationReply(String key, String text) {
            this.key = key;
            this.text = text;
        }

        NotificationReply(PayloadReader reader) throws LinkException {
            key = reader.string("key");
            text = reader.string("text");
        }

        @Override public Type type() {
            return Type.NOTIFICATION_REPLY;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.string(key, "key");
            writer.string(text, "text");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof NotificationReply)) return false;
            NotificationReply other = (NotificationReply) object;
            return Objects.equals(key, other.key)
                && Objects.equals(text, other.text);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.NOTIFICATION_REPLY, key, text);
        }
    }

    public static final class NotificationAction implements LinkMessage {
        public final String key;
        public final int index;

        public NotificationAction(String key, int index) {
            this.key = key;
            this.index = index;
        }

        NotificationAction(PayloadReader reader) throws LinkException {
            key = reader.string("key");
            index = reader.u8("index");
        }

        @Override public Type type() {
            return Type.NOTIFICATION_ACTION;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.string(key, "key");
            writer.u8(index, "index");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof NotificationAction)) return false;
            NotificationAction other = (NotificationAction) object;
            return Objects.equals(key, other.key)
                && index == other.index;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.NOTIFICATION_ACTION, key, index);
        }
    }

    public static final class DismissNotification implements LinkMessage {
        public final String key;

        public DismissNotification(String key) {
            this.key = key;
        }

        DismissNotification(PayloadReader reader) throws LinkException {
            key = reader.string("key");
        }

        @Override public Type type() {
            return Type.DISMISS_NOTIFICATION;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.string(key, "key");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof DismissNotification)) return false;
            DismissNotification other = (DismissNotification) object;
            return Objects.equals(key, other.key);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.DISMISS_NOTIFICATION, key);
        }
    }

    public static final class OpenNotification implements LinkMessage {
        public final String key;
        public final long display;

        public OpenNotification(String key, long display) {
            this.key = key;
            this.display = display;
        }

        OpenNotification(PayloadReader reader) throws LinkException {
            key = reader.string("key");
            display = reader.u32("display");
        }

        @Override public Type type() {
            return Type.OPEN_NOTIFICATION;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.string(key, "key");
            writer.u32(display, "display");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof OpenNotification)) return false;
            OpenNotification other = (OpenNotification) object;
            return Objects.equals(key, other.key)
                && display == other.display;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.OPEN_NOTIFICATION, key, display);
        }
    }

    public static final class NowPlaying implements LinkMessage {
        public final boolean active;
        public final boolean playing;
        public final String app;
        public final String appLabel;
        public final String title;
        public final String artist;
        public final String album;
        public final long durationMs;
        public final long positionMs;
        public final byte[] artwork;

        public NowPlaying(boolean active, boolean playing, String app, String appLabel, String title, String artist, String album, long durationMs, long positionMs, byte[] artwork) {
            this.active = active;
            this.playing = playing;
            this.app = app;
            this.appLabel = appLabel;
            this.title = title;
            this.artist = artist;
            this.album = album;
            this.durationMs = durationMs;
            this.positionMs = positionMs;
            this.artwork = artwork;
        }

        NowPlaying(PayloadReader reader) throws LinkException {
            active = reader.bool("active");
            playing = reader.bool("playing");
            app = reader.string("app");
            appLabel = reader.string("appLabel");
            title = reader.string("title");
            artist = reader.string("artist");
            album = reader.string("album");
            durationMs = reader.u64("durationMs");
            positionMs = reader.u64("positionMs");
            artwork = reader.bytes("artwork");
        }

        @Override public Type type() {
            return Type.NOW_PLAYING;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.bool(active, "active");
            writer.bool(playing, "playing");
            writer.string(app, "app");
            writer.string(appLabel, "appLabel");
            writer.string(title, "title");
            writer.string(artist, "artist");
            writer.string(album, "album");
            writer.u64(durationMs, "durationMs");
            writer.u64(positionMs, "positionMs");
            writer.bytes(artwork, "artwork");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof NowPlaying)) return false;
            NowPlaying other = (NowPlaying) object;
            return active == other.active
                && playing == other.playing
                && Objects.equals(app, other.app)
                && Objects.equals(appLabel, other.appLabel)
                && Objects.equals(title, other.title)
                && Objects.equals(artist, other.artist)
                && Objects.equals(album, other.album)
                && durationMs == other.durationMs
                && positionMs == other.positionMs
                && Arrays.equals(artwork, other.artwork);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.NOW_PLAYING, active, playing, app, appLabel, title, artist, album, durationMs, positionMs, Arrays.hashCode(artwork));
        }
    }

    public static final class MediaCommand implements LinkMessage {
        public final MediaAction action;

        public MediaCommand(MediaAction action) {
            this.action = action;
        }

        MediaCommand(PayloadReader reader) throws LinkException {
            action = MediaAction.read(reader, "action");
        }

        @Override public Type type() {
            return Type.MEDIA_COMMAND;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u8(action.value, "action");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof MediaCommand)) return false;
            MediaCommand other = (MediaCommand) object;
            return Objects.equals(action, other.action);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.MEDIA_COMMAND, action);
        }
    }

    public static final class CallCommand implements LinkMessage {
        public final String key;
        public final CallAction action;

        public CallCommand(String key, CallAction action) {
            this.key = key;
            this.action = action;
        }

        CallCommand(PayloadReader reader) throws LinkException {
            key = reader.string("key");
            action = CallAction.read(reader, "action");
        }

        @Override public Type type() {
            return Type.CALL_COMMAND;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.string(key, "key");
            writer.u8(action.value, "action");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof CallCommand)) return false;
            CallCommand other = (CallCommand) object;
            return Objects.equals(key, other.key)
                && Objects.equals(action, other.action);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.CALL_COMMAND, key, action);
        }
    }

    public static final class AnswerCall implements LinkMessage {
        public final String key;

        public AnswerCall(String key) {
            this.key = key;
        }

        AnswerCall(PayloadReader reader) throws LinkException {
            key = reader.string("key");
        }

        @Override public Type type() {
            return Type.ANSWER_CALL;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.string(key, "key");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof AnswerCall)) return false;
            AnswerCall other = (AnswerCall) object;
            return Objects.equals(key, other.key);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.ANSWER_CALL, key);
        }
    }

    public static final class HangUpCall implements LinkMessage {
        public final String key;

        public HangUpCall(String key) {
            this.key = key;
        }

        HangUpCall(PayloadReader reader) throws LinkException {
            key = reader.string("key");
        }

        @Override public Type type() {
            return Type.HANG_UP_CALL;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.string(key, "key");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof HangUpCall)) return false;
            HangUpCall other = (HangUpCall) object;
            return Objects.equals(key, other.key);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.HANG_UP_CALL, key);
        }
    }

    public static final class CallState implements LinkMessage {
        public final CallPhase phase;

        public CallState(CallPhase phase) {
            this.phase = phase;
        }

        CallState(PayloadReader reader) throws LinkException {
            phase = CallPhase.read(reader, "phase");
        }

        @Override public Type type() {
            return Type.CALL_STATE;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u8(phase.value, "phase");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof CallState)) return false;
            CallState other = (CallState) object;
            return Objects.equals(phase, other.phase);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.CALL_STATE, phase);
        }
    }

    public static final class CallerVoice implements LinkMessage {
        public final byte[] pcm;

        public CallerVoice(byte[] pcm) {
            this.pcm = pcm;
        }

        CallerVoice(PayloadReader reader) throws LinkException {
            pcm = reader.bytes("pcm");
        }

        @Override public Type type() {
            return Type.CALLER_VOICE;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.bytes(pcm, "pcm");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof CallerVoice)) return false;
            CallerVoice other = (CallerVoice) object;
            return Arrays.equals(pcm, other.pcm);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.CALLER_VOICE, Arrays.hashCode(pcm));
        }
    }

    public static final class MacVoice implements LinkMessage {
        public final byte[] pcm;

        public MacVoice(byte[] pcm) {
            this.pcm = pcm;
        }

        MacVoice(PayloadReader reader) throws LinkException {
            pcm = reader.bytes("pcm");
        }

        @Override public Type type() {
            return Type.MAC_VOICE;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.bytes(pcm, "pcm");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof MacVoice)) return false;
            MacVoice other = (MacVoice) object;
            return Arrays.equals(pcm, other.pcm);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.MAC_VOICE, Arrays.hashCode(pcm));
        }
    }

    public static final class SeekMedia implements LinkMessage {
        public final long positionMs;

        public SeekMedia(long positionMs) {
            this.positionMs = positionMs;
        }

        SeekMedia(PayloadReader reader) throws LinkException {
            positionMs = reader.u64("positionMs");
        }

        @Override public Type type() {
            return Type.SEEK_MEDIA;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u64(positionMs, "positionMs");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof SeekMedia)) return false;
            SeekMedia other = (SeekMedia) object;
            return positionMs == other.positionMs;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.SEEK_MEDIA, positionMs);
        }
    }

    public static final class AboutMac implements LinkMessage {
        public final String name;

        public AboutMac(String name) {
            this.name = name;
        }

        AboutMac(PayloadReader reader) throws LinkException {
            name = reader.string("name");
        }

        @Override public Type type() {
            return Type.ABOUT_MAC;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.string(name, "name");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof AboutMac)) return false;
            AboutMac other = (AboutMac) object;
            return Objects.equals(name, other.name);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.ABOUT_MAC, name);
        }
    }

    public static final class PhoneGives implements LinkMessage {
        public final int files;
        public final byte[] text;

        public PhoneGives(int files, byte[] text) {
            this.files = files;
            this.text = text;
        }

        PhoneGives(PayloadReader reader) throws LinkException {
            files = reader.u8("files");
            text = reader.bytes("text");
        }

        @Override public Type type() {
            return Type.PHONE_GIVES;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u8(files, "files");
            writer.bytes(text, "text");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof PhoneGives)) return false;
            PhoneGives other = (PhoneGives) object;
            return files == other.files
                && Arrays.equals(text, other.text);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.PHONE_GIVES, files, Arrays.hashCode(text));
        }
    }

    public static final class PhoneForgets implements LinkMessage {
        public PhoneForgets() {
        }

        @Override public Type type() {
            return Type.PHONE_FORGETS;
        }

        @Override public void write(PayloadWriter writer) {
        }

        @Override public boolean equals(Object object) {
            return object instanceof PhoneForgets;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.PHONE_FORGETS);
        }
    }

    public static final class OpenTransfer implements LinkMessage {
        public final UUID transfer;

        public OpenTransfer(UUID transfer) {
            this.transfer = transfer;
        }

        OpenTransfer(PayloadReader reader) throws LinkException {
            transfer = reader.id("transfer");
        }

        @Override public Type type() {
            return Type.OPEN_TRANSFER;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.id(transfer, "transfer");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof OpenTransfer)) return false;
            OpenTransfer other = (OpenTransfer) object;
            return Objects.equals(transfer, other.transfer);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.OPEN_TRANSFER, transfer);
        }
    }

    public static final class TransferOpened implements LinkMessage {
        public final boolean resumed;
        public final String savedName;

        public TransferOpened(boolean resumed, String savedName) {
            this.resumed = resumed;
            this.savedName = savedName;
        }

        TransferOpened(PayloadReader reader) throws LinkException {
            resumed = reader.bool("resumed");
            savedName = reader.string("savedName");
        }

        @Override public Type type() {
            return Type.TRANSFER_OPENED;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.bool(resumed, "resumed");
            writer.string(savedName, "savedName");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof TransferOpened)) return false;
            TransferOpened other = (TransferOpened) object;
            return resumed == other.resumed
                && Objects.equals(savedName, other.savedName);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.TRANSFER_OPENED, resumed, savedName);
        }
    }

    public static final class OfferFile implements LinkMessage {
        public final long request;
        public final String path;
        public final long size;
        public final long modifiedMs;

        public OfferFile(long request, String path, long size, long modifiedMs) {
            this.request = request;
            this.path = path;
            this.size = size;
            this.modifiedMs = modifiedMs;
        }

        OfferFile(PayloadReader reader) throws LinkException {
            request = reader.u32("request");
            path = reader.string("path");
            size = reader.u64("size");
            modifiedMs = reader.u64("modifiedMs");
        }

        @Override public Type type() {
            return Type.OFFER_FILE;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(request, "request");
            writer.string(path, "path");
            writer.u64(size, "size");
            writer.u64(modifiedMs, "modifiedMs");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof OfferFile)) return false;
            OfferFile other = (OfferFile) object;
            return request == other.request
                && Objects.equals(path, other.path)
                && size == other.size
                && modifiedMs == other.modifiedMs;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.OFFER_FILE, request, path, size, modifiedMs);
        }
    }

    public static final class FileHeld implements LinkMessage {
        public final long request;
        public final boolean complete;
        public final byte[] hashes;

        public FileHeld(long request, boolean complete, byte[] hashes) {
            this.request = request;
            this.complete = complete;
            this.hashes = hashes;
        }

        FileHeld(PayloadReader reader) throws LinkException {
            request = reader.u32("request");
            complete = reader.bool("complete");
            hashes = reader.bytes("hashes");
        }

        @Override public Type type() {
            return Type.FILE_HELD;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(request, "request");
            writer.bool(complete, "complete");
            writer.bytes(hashes, "hashes");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof FileHeld)) return false;
            FileHeld other = (FileHeld) object;
            return request == other.request
                && complete == other.complete
                && Arrays.equals(hashes, other.hashes);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.FILE_HELD, request, complete, Arrays.hashCode(hashes));
        }
    }

    public static final class FileBlock implements LinkMessage {
        public final long request;
        public final long index;
        public final byte[] hash;
        public final byte[] data;

        public FileBlock(long request, long index, byte[] hash, byte[] data) {
            this.request = request;
            this.index = index;
            this.hash = hash;
            this.data = data;
        }

        FileBlock(PayloadReader reader) throws LinkException {
            request = reader.u32("request");
            index = reader.u32("index");
            hash = reader.bytes("hash");
            data = reader.bytes("data");
        }

        @Override public Type type() {
            return Type.FILE_BLOCK;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(request, "request");
            writer.u32(index, "index");
            writer.bytes(hash, "hash");
            writer.bytes(data, "data");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof FileBlock)) return false;
            FileBlock other = (FileBlock) object;
            return request == other.request
                && index == other.index
                && Arrays.equals(hash, other.hash)
                && Arrays.equals(data, other.data);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.FILE_BLOCK, request, index, Arrays.hashCode(hash), Arrays.hashCode(data));
        }
    }

    public static final class BlockSaved implements LinkMessage {
        public final long request;
        public final long index;

        public BlockSaved(long request, long index) {
            this.request = request;
            this.index = index;
        }

        BlockSaved(PayloadReader reader) throws LinkException {
            request = reader.u32("request");
            index = reader.u32("index");
        }

        @Override public Type type() {
            return Type.BLOCK_SAVED;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(request, "request");
            writer.u32(index, "index");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof BlockSaved)) return false;
            BlockSaved other = (BlockSaved) object;
            return request == other.request
                && index == other.index;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.BLOCK_SAVED, request, index);
        }
    }

    public static final class FinishFile implements LinkMessage {
        public final long request;

        public FinishFile(long request) {
            this.request = request;
        }

        FinishFile(PayloadReader reader) throws LinkException {
            request = reader.u32("request");
        }

        @Override public Type type() {
            return Type.FINISH_FILE;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(request, "request");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof FinishFile)) return false;
            FinishFile other = (FinishFile) object;
            return request == other.request;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.FINISH_FILE, request);
        }
    }

    public static final class MakeFolder implements LinkMessage {
        public final long request;
        public final String path;

        public MakeFolder(long request, String path) {
            this.request = request;
            this.path = path;
        }

        MakeFolder(PayloadReader reader) throws LinkException {
            request = reader.u32("request");
            path = reader.string("path");
        }

        @Override public Type type() {
            return Type.MAKE_FOLDER;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(request, "request");
            writer.string(path, "path");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof MakeFolder)) return false;
            MakeFolder other = (MakeFolder) object;
            return request == other.request
                && Objects.equals(path, other.path);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.MAKE_FOLDER, request, path);
        }
    }

    public static final class FileResult implements LinkMessage {
        public final long request;
        public final FileOutcome outcome;
        public final String detail;

        public FileResult(long request, FileOutcome outcome, String detail) {
            this.request = request;
            this.outcome = outcome;
            this.detail = detail;
        }

        FileResult(PayloadReader reader) throws LinkException {
            request = reader.u32("request");
            outcome = FileOutcome.read(reader, "outcome");
            detail = reader.string("detail");
        }

        @Override public Type type() {
            return Type.FILE_RESULT;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(request, "request");
            writer.u8(outcome.value, "outcome");
            writer.string(detail, "detail");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof FileResult)) return false;
            FileResult other = (FileResult) object;
            return request == other.request
                && Objects.equals(outcome, other.outcome)
                && Objects.equals(detail, other.detail);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.FILE_RESULT, request, outcome, detail);
        }
    }

    public static final class FinishTransfer implements LinkMessage {
        public final long files;

        public FinishTransfer(long files) {
            this.files = files;
        }

        FinishTransfer(PayloadReader reader) throws LinkException {
            files = reader.u32("files");
        }

        @Override public Type type() {
            return Type.FINISH_TRANSFER;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u32(files, "files");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof FinishTransfer)) return false;
            FinishTransfer other = (FinishTransfer) object;
            return files == other.files;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.FINISH_TRANSFER, files);
        }
    }

    public static final class TransferFinished implements LinkMessage {
        public final FileOutcome outcome;
        public final String savedName;
        public final String detail;

        public TransferFinished(FileOutcome outcome, String savedName, String detail) {
            this.outcome = outcome;
            this.savedName = savedName;
            this.detail = detail;
        }

        TransferFinished(PayloadReader reader) throws LinkException {
            outcome = FileOutcome.read(reader, "outcome");
            savedName = reader.string("savedName");
            detail = reader.string("detail");
        }

        @Override public Type type() {
            return Type.TRANSFER_FINISHED;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u8(outcome.value, "outcome");
            writer.string(savedName, "savedName");
            writer.string(detail, "detail");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof TransferFinished)) return false;
            TransferFinished other = (TransferFinished) object;
            return Objects.equals(outcome, other.outcome)
                && Objects.equals(savedName, other.savedName)
                && Objects.equals(detail, other.detail);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.TRANSFER_FINISHED, outcome, savedName, detail);
        }
    }

    public static final class DropTransfer implements LinkMessage {
        public DropTransfer() {
        }

        @Override public Type type() {
            return Type.DROP_TRANSFER;
        }

        @Override public void write(PayloadWriter writer) {
        }

        @Override public boolean equals(Object object) {
            return object instanceof DropTransfer;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.DROP_TRANSFER);
        }
    }

    public static final class OpenShared implements LinkMessage {
        public final UUID file;

        public OpenShared(UUID file) {
            this.file = file;
        }

        OpenShared(PayloadReader reader) throws LinkException {
            file = reader.id("file");
        }

        @Override public Type type() {
            return Type.OPEN_SHARED;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.id(file, "file");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof OpenShared)) return false;
            OpenShared other = (OpenShared) object;
            return Objects.equals(file, other.file);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.OPEN_SHARED, file);
        }
    }

    public static final class FetchFile implements LinkMessage {
        public final UUID file;
        public final long offset;

        public FetchFile(UUID file, long offset) {
            this.file = file;
            this.offset = offset;
        }

        FetchFile(PayloadReader reader) throws LinkException {
            file = reader.id("file");
            offset = reader.u64("offset");
        }

        @Override public Type type() {
            return Type.FETCH_FILE;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.id(file, "file");
            writer.u64(offset, "offset");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof FetchFile)) return false;
            FetchFile other = (FetchFile) object;
            return Objects.equals(file, other.file)
                && offset == other.offset;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.FETCH_FILE, file, offset);
        }
    }

    public static final class FetchStarted implements LinkMessage {
        public final long offset;

        public FetchStarted(long offset) {
            this.offset = offset;
        }

        FetchStarted(PayloadReader reader) throws LinkException {
            offset = reader.u64("offset");
        }

        @Override public Type type() {
            return Type.FETCH_STARTED;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u64(offset, "offset");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof FetchStarted)) return false;
            FetchStarted other = (FetchStarted) object;
            return offset == other.offset;
        }

        @Override public int hashCode() {
            return Objects.hash(Type.FETCH_STARTED, offset);
        }
    }

    public static final class FetchData implements LinkMessage {
        public final byte[] data;

        public FetchData(byte[] data) {
            this.data = data;
        }

        FetchData(PayloadReader reader) throws LinkException {
            data = reader.bytes("data");
        }

        @Override public Type type() {
            return Type.FETCH_DATA;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.bytes(data, "data");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof FetchData)) return false;
            FetchData other = (FetchData) object;
            return Arrays.equals(data, other.data);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.FETCH_DATA, Arrays.hashCode(data));
        }
    }

    public static final class FetchEnded implements LinkMessage {
        public final FileOutcome outcome;
        public final byte[] hash;
        public final String detail;

        public FetchEnded(FileOutcome outcome, byte[] hash, String detail) {
            this.outcome = outcome;
            this.hash = hash;
            this.detail = detail;
        }

        FetchEnded(PayloadReader reader) throws LinkException {
            outcome = FileOutcome.read(reader, "outcome");
            hash = reader.bytes("hash");
            detail = reader.string("detail");
        }

        @Override public Type type() {
            return Type.FETCH_ENDED;
        }

        @Override public void write(PayloadWriter writer) throws LinkException {
            writer.u8(outcome.value, "outcome");
            writer.bytes(hash, "hash");
            writer.string(detail, "detail");
        }

        @Override public boolean equals(Object object) {
            if (!(object instanceof FetchEnded)) return false;
            FetchEnded other = (FetchEnded) object;
            return Objects.equals(outcome, other.outcome)
                && Arrays.equals(hash, other.hash)
                && Objects.equals(detail, other.detail);
        }

        @Override public int hashCode() {
            return Objects.hash(Type.FETCH_ENDED, outcome, Arrays.hashCode(hash), detail);
        }
    }
}
