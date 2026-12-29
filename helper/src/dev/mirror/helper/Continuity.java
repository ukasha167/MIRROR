package dev.mirror.helper;

import dev.mirror.link.LinkMessage;
import dev.mirror.link.LinkMessages.AnswerCall;
import dev.mirror.link.LinkMessages.CallAction;
import dev.mirror.link.LinkMessages.CallCommand;
import dev.mirror.link.LinkMessages.DismissNotification;
import dev.mirror.link.LinkMessages.HangUpCall;
import dev.mirror.link.LinkMessages.MacVoice;
import dev.mirror.link.LinkMessages.MediaCommand;
import dev.mirror.link.LinkMessages.NotificationAction;
import dev.mirror.link.LinkMessages.NotificationRemoved;
import dev.mirror.link.LinkMessages.NotificationReply;
import dev.mirror.link.LinkMessages.NowPlaying;
import dev.mirror.link.LinkMessages.OpenNotification;
import dev.mirror.link.LinkMessages.PhoneNotification;
import dev.mirror.link.LinkMessages.SeekMedia;
import dev.mirror.link.LinkMessages.WatchContinuity;
import java.util.concurrent.Executor;

/**
 * Relays notifications, inline replies, media playback, incoming calls and Live Updates between
 * Mirror's Android app and the Mac without needing an open screen session.
 */
final class Continuity implements ContinuityPhone.Events {
    static final int MAX_REPLY_CHARS = 4_096;
    static final int MAX_ACTION_INDEX = 2;
    static final int MAX_ICON_BYTES = 32 * 1024;
    static final int MAX_ARTWORK_BYTES = 64 * 1024;

    private final ContinuityPhone phone;
    private static final long APP_RESTART_MS = 2_000;

    private final Executor worker;
    private final Timers timers;
    /** Null without a phone. */
    private final MacCall calls;
    private volatile ControlLink mac;
    private volatile boolean watching;

    Continuity(ContinuityPhone phone, CallSound sound, Executor worker, Timers timers) {
        this.phone = phone;
        this.worker = worker;
        this.timers = timers;
        calls = phone == null ? null : new MacCall(phone, sound, worker, timers);
        if (phone != null) phone.listen(this);
    }

    static Continuity none() {
        return new Continuity(null, null, Runnable::run, null);
    }

    static boolean takes(LinkMessage message) {
        switch (message.type()) {
            case WATCH_CONTINUITY:
            case NOTIFICATION_REPLY:
            case NOTIFICATION_ACTION:
            case DISMISS_NOTIFICATION:
            case OPEN_NOTIFICATION:
            case MEDIA_COMMAND:
            case SEEK_MEDIA:
            case CALL_COMMAND:
            case ANSWER_CALL:
            case HANG_UP_CALL:
            case MAC_VOICE:
                return true;
            default:
                return false;
        }
    }

    /** Null, or what the Mac sent wrong. */
    String handle(ControlLink link, LinkMessage message) {
        mac = link;
        switch (message.type()) {
            case WATCH_CONTINUITY: {
                boolean on = ((WatchContinuity) message).on;
                watching = on;
                if (on) run("Continuity sync failed", () -> need().sync());
                return null;
            }
            case NOTIFICATION_REPLY: {
                NotificationReply reply = (NotificationReply) message;
                if (reply.key.isEmpty()) return "NotificationReply arrived with an empty key.";
                if (reply.text.length() > MAX_REPLY_CHARS) {
                    return "NotificationReply text has " + reply.text.length() + " chars. Expected at most " + MAX_REPLY_CHARS + ".";
                }
                run("Notification reply failed", () -> need().reply(reply.key, reply.text));
                return null;
            }
            case NOTIFICATION_ACTION: {
                NotificationAction action = (NotificationAction) message;
                if (action.key.isEmpty()) return "NotificationAction arrived with an empty key.";
                if (action.index > MAX_ACTION_INDEX) {
                    return "NotificationAction index is " + action.index + ". Expected 0 to " + MAX_ACTION_INDEX + ".";
                }
                run("Notification action failed", () -> need().invokeAction(action.key, action.index));
                return null;
            }
            case DISMISS_NOTIFICATION: {
                DismissNotification dismiss = (DismissNotification) message;
                if (dismiss.key.isEmpty()) return "DismissNotification arrived with an empty key.";
                run("Notification dismiss failed", () -> need().dismiss(dismiss.key));
                return null;
            }
            case OPEN_NOTIFICATION: {
                OpenNotification open = (OpenNotification) message;
                if (open.key.isEmpty()) return "OpenNotification arrived with an empty key.";
                run("Notification open failed", () -> need().open(open.key, (int) open.display));
                return null;
            }
            case MEDIA_COMMAND: {
                MediaCommand media = (MediaCommand) message;
                run("Media command failed", () -> need().mediaCommand(media.action));
                return null;
            }
            case SEEK_MEDIA: {
                long place = ((SeekMedia) message).positionMs;
                // Unsigned on the wire.
                if (place < 0) return "SeekMedia has position " + Long.toUnsignedString(place) + ". Expected at most " + Long.MAX_VALUE + ".";
                run("Seek failed", () -> need().seekMedia(place));
                return null;
            }
            case CALL_COMMAND: {
                CallCommand call = (CallCommand) message;
                if (call.key.isEmpty()) return "CallCommand arrived with an empty key.";
                if (call.action == CallAction.SILENCE) run("The phone cannot stop ringing", () -> calls.silence());
                run("Call command failed", () -> need().callCommand(call.key, call.action));
                return null;
            }
            case ANSWER_CALL: {
                AnswerCall answer = (AnswerCall) message;
                if (answer.key.isEmpty()) return "AnswerCall arrived with an empty key.";
                if (calls != null) worker.execute(() -> calls.answer(link, answer.key));
                return null;
            }
            case HANG_UP_CALL: {
                HangUpCall hangUp = (HangUpCall) message;
                if (hangUp.key.isEmpty()) return "HangUpCall arrived with an empty key.";
                if (calls != null) worker.execute(() -> calls.hangUp(hangUp.key));
                return null;
            }
            case MAC_VOICE: {
                byte[] pcm = ((MacVoice) message).pcm;
                if (pcm.length > MacCall.MAX_VOICE_BYTES || pcm.length % 2 != 0) {
                    return "MacVoice has " + pcm.length + " bytes. Expected an even number, at most " + MacCall.MAX_VOICE_BYTES + ".";
                }
                if (calls != null) calls.say(link, pcm);
                return null;
            }
            default:
                return null;
        }
    }

    void lost(ControlLink link) {
        if (calls != null) worker.execute(() -> calls.lost(link));
        if (mac != link) return;
        mac = null;
        watching = false;
    }

    // Events from the phone

    @Override
    public void notification(PhoneNotification notice) {
        if (!watching) return;
        byte[] icon = notice.icon.length <= MAX_ICON_BYTES ? notice.icon : new byte[0];
        PhoneNotification safe = icon == notice.icon ? notice : new PhoneNotification(
            notice.key, notice.app, notice.appLabel, notice.title, notice.text, notice.timestampMs,
            notice.kind, notice.clearable, notice.replyLabel, notice.actions, notice.liveStatus,
            notice.progress, notice.chronometerEndMs, notice.accentColor, icon, notice.redacted, notice.quiet);
        tell(safe);
    }

    @Override
    public void removed(String key) {
        if (!watching || key == null || key.isEmpty()) return;
        tell(new NotificationRemoved(key));
    }

    @Override
    public void nowPlaying(NowPlaying media) {
        if (!watching) return;
        byte[] art = media.artwork.length <= MAX_ARTWORK_BYTES ? media.artwork : new byte[0];
        NowPlaying safe = art == media.artwork ? media : new NowPlaying(
            media.active, media.playing, media.app, media.appLabel, media.title, media.artist, media.album,
            media.durationMs, media.positionMs, art);
        tell(safe);
    }

    /** Asks once. Connecting starts the app, and its listener sends everything when Android has bound it again. */
    @Override
    public void appDied() {
        timers.after(APP_RESTART_MS, () -> {
            if (watching) run("Continuity did not come back", () -> need().sync());
        });
    }

    private ContinuityPhone need() {
        if (phone == null) throw new UnsupportedOperationException("This phone cannot relay continuity.");
        return phone;
    }

    private void tell(LinkMessage message) {
        ControlLink link = mac;
        if (link == null) return;
        synchronized (link) {
            link.send(message);
        }
    }

    private void run(String problem, SessionScreen.Work work) {
        if (phone != null) worker.execute(() -> SessionScreen.guarded(problem, work));
    }
}
