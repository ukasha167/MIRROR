package dev.mirror.helper;

import dev.mirror.link.FrameReader;
import dev.mirror.link.LinkMessage;
import dev.mirror.link.LinkMessages.AboutMac;
import dev.mirror.link.LinkMessages.BackGesture;
import dev.mirror.link.LinkMessages.CheckUninstall;
import dev.mirror.link.LinkMessages.CloseSession;
import dev.mirror.link.LinkMessages.EndReason;
import dev.mirror.link.LinkMessages.ErrorCode;
import dev.mirror.link.LinkMessages.Failure;
import dev.mirror.link.LinkMessages.GetAppIcon;
import dev.mirror.link.LinkMessages.GetTaskPicture;
import dev.mirror.link.LinkMessages.GetWallpaper;
import dev.mirror.link.LinkMessages.HardKeys;
import dev.mirror.link.LinkMessages.LaunchApp;
import dev.mirror.link.LinkMessages.ListApps;
import dev.mirror.link.LinkMessages.ListTasks;
import dev.mirror.link.LinkMessages.OpenOnPhone;
import dev.mirror.link.LinkMessages.OpenSession;
import dev.mirror.link.LinkMessages.Ping;
import dev.mirror.link.LinkMessages.Pong;
import dev.mirror.link.LinkMessages.ReserveBars;
import dev.mirror.link.LinkMessages.ResizeDisplay;
import dev.mirror.link.LinkMessages.ScrcpyControl;
import dev.mirror.link.LinkMessages.SessionEnded;
import dev.mirror.link.LinkMessages.SetBitRate;
import dev.mirror.link.LinkMessages.SetQuickSetting;
import dev.mirror.link.LinkMessages.SetVideoPaused;
import dev.mirror.link.LinkMessages.TaskCommand;
import dev.mirror.link.LinkMessages.TouchPair;
import dev.mirror.link.LinkMessages.TouchpadScroll;
import dev.mirror.link.LinkMessages.UninstallApp;
import java.io.IOException;
import java.util.UUID;

/**
 * Serves one control connection after Welcome.
 *
 * SetBitRate, RequestKeyFrame, SetVideoPaused, OpenHome, ScrcpyControl and the messages about tasks
 * and the screen name no session, so a control connection drives one session at a time: the one of its last OpenSession.
 */
final class ControlConnection implements ControlLink {
    /** Room for a few clipboard texts. More means that the Mac stopped reading. */
    private static final int LIMIT_BYTES = 4 * 1024 * 1024;

    /** In pixels. Far more than any phone's bar. */
    static final int LARGEST_BAR = 1_000;

    private final SessionRegistry registry;
    private final Runnable abort;
    private final Runnable endSoon;
    final MessageQueue queue = new MessageQueue(LIMIT_BYTES);
    private volatile Session session;

    /**
     * abort closes the socket at once. endSoon does so after the time that the last messages may
     * take. Neither may block.
     */
    ControlConnection(SessionRegistry registry, Runnable abort, Runnable endSoon) {
        this.registry = registry;
        this.abort = abort;
        this.endSoon = endSoon;
    }

    /** Reads until the Mac closes the connection or breaks the protocol. */
    void serve(FrameReader reader) throws IOException {
        try {
            for (LinkMessage message = reader.next(); message != null; message = reader.next()) {
                Session current = session;
                if (current != null) current.heard(this);
                if (message instanceof AboutMac) {
                    registry.page().named(this, ((AboutMac) message).name);
                } else if (Share.takes(message)) {
                    String mistake = registry.share().handle(this, message);
                    if (mistake != null) {
                        fail(ErrorCode.MALFORMED_MESSAGE, mistake);
                        return;
                    }
                } else if (Continuity.takes(message)) {
                    String mistake = registry.continuity().handle(this, message);
                    if (mistake != null) {
                        fail(ErrorCode.MALFORMED_MESSAGE, mistake);
                        return;
                    }
                } else if (!handle(message, current)) return;
            }
        } finally {
            Session current = session;
            if (current != null) current.lost(this);
            registry.share().lost(this);
            registry.continuity().lost(this);
            registry.page().lost(this);
        }
    }

    /** True while a session needs this connection. */
    boolean isBusy() {
        Session current = session;
        return current != null && registry.find(current.request.id) == current;
    }

    /** False when the connection has to close. */
    private boolean handle(LinkMessage message, Session current) {
        switch (message.type()) {
            case PING: {
                Ping ping = (Ping) message;
                // The clock of VideoFrame.timeUs, so the Mac can tell how old a picture is.
                send(new Pong(ping.sequence, ping.macTimeUs, System.nanoTime() / 1000));
                return true;
            }
            case OPEN_SESSION:
                return open((OpenSession) message);
            case CLOSE_SESSION:
                close(((CloseSession) message).session);
                return true;
            case SET_BIT_RATE:
            case REQUEST_KEY_FRAME:
            case SET_VIDEO_PAUSED:
            case OPEN_HOME:
            case RESIZE_DISPLAY:
            case TOUCHPAD_SCROLL:
            case TOUCH_PAIR:
            case EDIT_TEXT:
            case PRESS_KEY:
            case HARD_KEYS:
            case SCRCPY_CONTROL:
            case LIST_TASKS:
            case GET_TASK_PICTURE:
            case TASK_COMMAND:
            case RESERVE_BARS:
            case CHECK_HIDDEN:
            case GO_BACK:
            case BACK_GESTURE:
            case OPEN_ON_PHONE:
            case LIST_APPS:
            case GET_APP_ICON:
            case LAUNCH_APP:
            case CHECK_UNINSTALL:
            case UNINSTALL_APP:
            case GET_WALLPAPER:
            case GET_QUICK_SETTINGS:
            case SET_QUICK_SETTING:
                if (current == null) return refuse(ErrorCode.UNEXPECTED_MESSAGE, message.type() + " arrived before OpenSession.");
                return forward(message, current);
            default:
                return refuse(ErrorCode.UNEXPECTED_MESSAGE, message.type() + " arrived after Welcome.");
        }
    }

    private boolean open(OpenSession message) {
        if (isBusy() && !session.request.id.equals(message.session)) {
            return refuse(ErrorCode.UNEXPECTED_MESSAGE,
                "OpenSession names a second session. Expected one session on each control connection.");
        }
        SessionRequest request;
        try {
            request = SessionRequest.of(message);
        } catch (IllegalArgumentException e) {
            return refuse(ErrorCode.MALFORMED_MESSAGE, e.getMessage());
        }
        session = registry.open(request, this);
        return session != null;
    }

    private void close(UUID id) {
        Session found = registry.find(id);
        if (found != null) found.end(EndReason.CLOSED_BY_MAC);
        // The session may have ended a moment ago, or belong to an older connection.
        if (found == null || found != session) send(new SessionEnded(id, EndReason.CLOSED_BY_MAC));
    }

    private boolean forward(LinkMessage message, Session current) {
        switch (message.type()) {
            case SET_BIT_RATE:
                current.setBitRate(this, SessionRequest.clampBitRate(((SetBitRate) message).bitsPerSecond));
                return true;
            case REQUEST_KEY_FRAME:
                current.requestKeyFrame(this);
                return true;
            case SET_VIDEO_PAUSED:
                current.pauseVideo(this, ((SetVideoPaused) message).paused);
                return true;
            case OPEN_HOME:
                current.openHome(this);
                return true;
            case TOUCH_PAIR:
                current.sendToChild(this, ControlMessages.touchPair((TouchPair) message));
                return true;
            case TOUCHPAD_SCROLL:
                current.sendToChild(this, ControlMessages.touchpadScroll((TouchpadScroll) message));
                return true;
            case EDIT_TEXT:
            case PRESS_KEY:
                current.type(this, message);
                return true;
            case HARD_KEYS:
                return press((HardKeys) message, current);
            case RESIZE_DISPLAY:
                return resize((ResizeDisplay) message, current);
            case LIST_TASKS:
                if (current.isDrivenBy(this)) current.tasks.list(((ListTasks) message).request);
                return true;
            case GET_TASK_PICTURE:
                if (current.isDrivenBy(this)) current.tasks.picture((GetTaskPicture) message);
                return true;
            case TASK_COMMAND:
                if (current.isUsedBy(this)) current.tasks.command((TaskCommand) message);
                return true;
            case RESERVE_BARS:
                return reserve((ReserveBars) message, current);
            case CHECK_HIDDEN:
                if (current.isDrivenBy(this)) current.screen.checkHidden();
                return true;
            case GO_BACK:
                if (current.isUsedBy(this)) current.screen.goBack();
                return true;
            case BACK_GESTURE:
                if (current.isUsedBy(this)) current.screen.back.swipe((BackGesture) message);
                return true;
            case OPEN_ON_PHONE:
                if (current.isDrivenBy(this)) current.screen.openOnPhone(((OpenOnPhone) message).task);
                return true;
            case LIST_APPS:
                if (current.isDrivenBy(this)) current.apps.list(((ListApps) message).request);
                return true;
            case GET_APP_ICON:
                if (current.isDrivenBy(this)) current.apps.icon((GetAppIcon) message);
                return true;
            case LAUNCH_APP:
                if (current.isUsedBy(this)) current.apps.launch((LaunchApp) message);
                return true;
            case CHECK_UNINSTALL:
                if (current.isDrivenBy(this)) current.apps.checkUninstall((CheckUninstall) message);
                return true;
            case UNINSTALL_APP:
                if (current.isUsedBy(this)) current.apps.uninstall((UninstallApp) message);
                return true;
            case GET_WALLPAPER:
                if (current.isDrivenBy(this)) current.status.wallpaper(((GetWallpaper) message).known);
                return true;
            case GET_QUICK_SETTINGS:
                if (current.isDrivenBy(this)) current.controls.refresh();
                return true;
            case SET_QUICK_SETTING:
                return setQuickSetting((SetQuickSetting) message, current);
            default: {
                byte[] control = ((ScrcpyControl) message).message;
                String problem = ControlMessages.problem(control);
                if (problem != null) return refuse(ErrorCode.MALFORMED_MESSAGE, problem);
                current.sendToChild(this, control);
                return true;
            }
        }
    }

    private boolean press(HardKeys message, Session current) {
        String problem = SessionKeys.problem(message);
        if (problem != null) return refuse(ErrorCode.MALFORMED_MESSAGE, problem);
        // A key that goes up shows no use.
        if (message.keys.length > 0 ? current.isUsedBy(this) : current.isDrivenBy(this)) current.keys.press(message);
        return true;
    }

    private boolean setQuickSetting(SetQuickSetting message, Session current) {
        String problem = QuickSettingsText.problem(message.control, message.value);
        if (problem != null) return refuse(ErrorCode.MALFORMED_MESSAGE, problem);
        if (current.isUsedBy(this)) current.controls.set(message);
        return true;
    }

    private boolean resize(ResizeDisplay message, Session current) {
        try {
            SessionRequest.checkDisplay("ResizeDisplay", message.width, message.height, message.dpi);
        } catch (IllegalArgumentException e) {
            return refuse(ErrorCode.MALFORMED_MESSAGE, e.getMessage());
        }
        current.sendToChild(this, ControlMessages.resizeDisplay(message.width, message.height, message.dpi));
        return true;
    }

    private boolean reserve(ReserveBars message, Session current) {
        if (message.top > LARGEST_BAR || message.bottom > LARGEST_BAR) {
            return refuse(ErrorCode.MALFORMED_MESSAGE, "ReserveBars has " + message.top + " and " + message.bottom
                + " pixels. Expected at most " + LARGEST_BAR + ".");
        }
        if (current.isDrivenBy(this)) current.screen.reserve(message);
        return true;
    }

    private boolean refuse(ErrorCode code, String detail) {
        fail(code, detail);
        return false;
    }

    // What the session calls

    @Override
    public void send(LinkMessage message) {
        if (!queue.offer(Frames.of(message))) abort.run();
    }

    @Override
    public void fail(ErrorCode code, String detail) {
        Trace.log("A control connection fails with " + code + ": " + detail);
        queue.offer(Frames.of(new Failure(code, shorten(detail))));
        close();
    }

    @Override
    public void close() {
        queue.finish();
        endSoon.run();
    }

    /** Failure has to fit 4 KiB. */
    static String shorten(String detail) {
        return detail.length() <= 500 ? detail : detail.substring(0, 500);
    }
}
