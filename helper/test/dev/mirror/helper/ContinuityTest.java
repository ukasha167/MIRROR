package dev.mirror.helper;

import dev.mirror.link.LinkMessage;
import dev.mirror.link.LinkMessages.CallAction;
import dev.mirror.link.LinkMessages.CallCommand;
import dev.mirror.link.LinkMessages.DismissNotification;
import dev.mirror.link.LinkMessages.ErrorCode;
import dev.mirror.link.LinkMessages.MediaAction;
import dev.mirror.link.LinkMessages.MediaCommand;
import dev.mirror.link.LinkMessages.NotificationAction;
import dev.mirror.link.LinkMessages.NotificationKind;
import dev.mirror.link.LinkMessages.NotificationRemoved;
import dev.mirror.link.LinkMessages.NotificationReply;
import dev.mirror.link.LinkMessages.NowPlaying;
import dev.mirror.link.LinkMessages.OpenNotification;
import dev.mirror.link.LinkMessages.PhoneNotification;
import dev.mirror.link.LinkMessages.SeekMedia;
import dev.mirror.link.LinkMessages.WatchContinuity;
import java.util.ArrayList;
import java.util.List;

/** Unit tests for link 1.18 continuity relay in the helper. */
public final class ContinuityTest {
    private static final class FakeLink implements ControlLink {
        final List<LinkMessage> sent = new ArrayList<>();

        @Override public void send(LinkMessage message) { sent.add(message); }
        @Override public void fail(ErrorCode code, String detail) {}
        @Override public void close() {}
    }

    private static final class FakePhone implements ContinuityPhone {
        Events events;
        final List<String> log = new ArrayList<>();

        @Override public void listen(Events events) { this.events = events; }
        @Override public void sync() { log.add("sync"); }
        @Override public void reply(String key, String text) { log.add("reply:" + key + ":" + text); }
        @Override public void invokeAction(String key, int index) { log.add("action:" + key + ":" + index); }
        @Override public void dismiss(String key) { log.add("dismiss:" + key); }
        @Override public void open(String key, int display) { log.add("open:" + key + ":" + display); }
        @Override public void mediaCommand(MediaAction action) { log.add("media:" + action); }
        @Override public void seekMedia(long positionMs) { log.add("seek:" + positionMs); }
        @Override public void answerCall(String key) { log.add("answer:" + key); }
        @Override public void hangUp(String key) { log.add("hangUp:" + key); }
        @Override public void callCommand(String key, CallAction action) { log.add("call:" + key + ":" + action); }
    }

    public static void streamsNotificationsAndMediaOnlyWhileWatching() {
        FakePhone phone = new FakePhone();
        Continuity relay = new Continuity(phone, new FakeCallSound(), Runnable::run, new FakeTimers());
        FakeLink mac = new FakeLink();

        PhoneNotification notice = new PhoneNotification("k1", "com.whatsapp", "WhatsApp", "Alice", "Hi", 1000L,
            NotificationKind.ALERT, true, "Reply", "Mark read", "", 255, 0L, 0L, new byte[] {1, 2}, false, false);
        phone.events.notification(notice);
        assert mac.sent.isEmpty() : "should ignore events before WatchContinuity(true)";

        assert relay.handle(mac, new WatchContinuity(true)) == null;
        assert phone.log.equals(List.of("sync"));

        phone.events.notification(notice);
        phone.events.removed("k1");
        phone.events.nowPlaying(new NowPlaying(true, true, "com.spotify.music", "Spotify", "Song", "Artist", "Album",
            180_000L, 12_000L, new byte[] {9, 8}));
        assert mac.sent.size() == 3;
        assert ((PhoneNotification) mac.sent.get(0)).key.equals("k1");
        assert ((NotificationRemoved) mac.sent.get(1)).key.equals("k1");
        assert ((NowPlaying) mac.sent.get(2)).title.equals("Song");

        relay.lost(mac);
        phone.events.removed("k2");
        assert mac.sent.size() == 3;
    }

    public static void dispatchesCommandsAndRejectsHostileInput() {
        FakePhone phone = new FakePhone();
        Continuity relay = new Continuity(phone, new FakeCallSound(), Runnable::run, new FakeTimers());
        FakeLink mac = new FakeLink();

        assert relay.handle(mac, new NotificationReply("k1", "On my way")) == null;
        assert relay.handle(mac, new NotificationAction("k1", 1)) == null;
        assert relay.handle(mac, new DismissNotification("k1")) == null;
        assert relay.handle(mac, new OpenNotification("k1", 7L)) == null;
        assert relay.handle(mac, new MediaCommand(MediaAction.NEXT)) == null;
        assert relay.handle(mac, new SeekMedia(61_500L)) == null;
        assert relay.handle(mac, new CallCommand("c1", CallAction.DECLINE)) == null;

        assert phone.log.equals(List.of(
            "reply:k1:On my way",
            "action:k1:1",
            "dismiss:k1",
            "open:k1:7",
            "media:NEXT",
            "seek:61500",
            "call:c1:DECLINE"
        ));

        // Hostile inputs
        assert relay.handle(mac, new SeekMedia(-1L)) != null;
        assert relay.handle(mac, new NotificationReply("", "hi")) != null;
        assert relay.handle(mac, new NotificationAction("k1", 3)) != null;
        assert relay.handle(mac, new DismissNotification("")) != null;
        assert relay.handle(mac, new CallCommand("", CallAction.SILENCE)) != null;
    }

    public static void asksAgainWhenTheAppDiedWhileTheMacWatches() {
        FakePhone phone = new FakePhone();
        FakeTimers timers = new FakeTimers();
        Continuity relay = new Continuity(phone, new FakeCallSound(), Runnable::run, timers);
        FakeLink mac = new FakeLink();
        relay.handle(mac, new WatchContinuity(true));
        phone.events.appDied();
        timers.advance(3_000);
        assert phone.log.equals(List.of("sync", "sync")) : phone.log;

        phone.events.appDied();
        relay.lost(mac);
        timers.advance(3_000);
        assert phone.log.size() == 2 : "nobody watches";
    }

    public static void dropsOversizedIconsAndArtwork() {
        FakePhone phone = new FakePhone();
        Continuity relay = new Continuity(phone, new FakeCallSound(), Runnable::run, new FakeTimers());
        FakeLink mac = new FakeLink();
        relay.handle(mac, new WatchContinuity(true));

        byte[] hugeIcon = new byte[Continuity.MAX_ICON_BYTES + 1];
        phone.events.notification(new PhoneNotification("k2", "app", "App", "T", "B", 1L,
            NotificationKind.ALERT, true, "", "", "", 255, 0L, 0L, hugeIcon, false, true));
        assert ((PhoneNotification) mac.sent.get(0)).icon.length == 0;
        assert ((PhoneNotification) mac.sent.get(0)).quiet;

        byte[] hugeArt = new byte[Continuity.MAX_ARTWORK_BYTES + 1];
        phone.events.nowPlaying(new NowPlaying(true, false, "app", "App", "T", "A", "", 1L, 0L, hugeArt));
        assert ((NowPlaying) mac.sent.get(1)).artwork.length == 0;
    }
}
