package dev.mirror.helper;

import dev.mirror.link.LinkMessages.CallAction;
import dev.mirror.link.LinkMessages.MediaAction;
import dev.mirror.link.LinkMessages.NowPlaying;
import dev.mirror.link.LinkMessages.PhoneNotification;

/** Notifications, inline replies, media playback, incoming calls and Live Updates on the phone. */
interface ContinuityPhone {
    void listen(Events events);

    void sync();

    void reply(String key, String text);

    void invokeAction(String key, int index);

    void dismiss(String key);

    void open(String key, int display);

    void mediaCommand(MediaAction action);

    void seekMedia(long positionMs);

    void callCommand(String key, CallAction action);

    void answerCall(String key);

    void hangUp(String key);

    interface Events {
        void notification(PhoneNotification notice);

        void removed(String key);

        void nowPlaying(NowPlaying media);

        void appDied();
    }
}
