package dev.mirror.helper;

import dev.mirror.link.LinkMessages.EndReason;
import dev.mirror.link.LinkMessages.ErrorCode;
import dev.mirror.link.LinkMessages.LinkReport;
import dev.mirror.link.LinkMessages.ScrcpyDevice;
import dev.mirror.link.LinkMessages.SessionEnded;
import dev.mirror.link.LinkMessages.SessionOpened;
import java.util.UUID;

/** A session's life with a clock that the test moves. */
public final class SessionTest {
    private static final int CONFIG = 32;
    private static final int FRAME = 33;

    private final FakeTimers timers = new FakeTimers();
    private final FakeChild.Starter starter = new FakeChild.Starter();
    private final SessionRegistry registry = new SessionRegistry(timers, starter);
    private final FakeLink link = new FakeLink();
    private final Session session = registry.open(Samples.request(Samples.ID), link);
    private final FakeChild child = starter.last();

    /** Pings like the Mac does. */
    private void ping(FakeLink from, long ms) {
        for (long i = 0; i < ms; i += 500) {
            session.heard(from);
            timers.advance(500);
        }
    }

    private static int type(byte[] message) {
        return message[1];
    }

    public static void opensWhenDisplayAndSizeAreKnown() {
        SessionTest test = new SessionTest();
        test.child.events.displayOpened(57);
        Check.equal(null, test.link.last(SessionOpened.class));
        test.child.events.videoSize(1080, 2336);
        SessionOpened opened = test.link.last(SessionOpened.class);
        Check.isTrue(!opened.resumed && opened.displayId == 57 && opened.height == 2336, "values");
    }

    public static void aChildThatFailsEndsTheAttempt() {
        SessionTest test = new SessionTest();
        test.child.events.ended("no encoder");
        Check.equal(ErrorCode.DISPLAY_FAILED, test.link.failure);
        Check.isTrue(test.child.stopped, "stopped");
        Check.equal(0, test.registry.count());
        Check.equal(0, test.timers.pending());
    }

    public static void aDisplayThatNeverOpensGivesUp() {
        SessionTest test = new SessionTest();
        test.ping(test.link, Session.START_MS);
        Check.equal(ErrorCode.DISPLAY_FAILED, test.link.failure);
        Check.equal(0, test.timers.pending());
    }

    public static void aLostDisplayIsReported() {
        SessionTest test = new SessionTest();
        test.child.open(57);
        test.child.events.ended("crash");
        Check.equal(EndReason.DISPLAY_LOST, test.link.last(SessionEnded.class).reason);
        Check.isTrue(!test.link.closed, "the Mac may open another session");
    }

    public static void silenceClosesConnectionsThenTheDisplay() {
        SessionTest test = new SessionTest();
        test.child.open(57);
        boolean[] closed = new boolean[1];
        test.session.attachVideo(() -> closed[0] = true);
        test.ping(test.link, 60_000);
        Check.isTrue(!test.link.closed, "pings keep it open");
        // The last ping was 500 ms ago.
        test.timers.advance(9_499);
        Check.isTrue(!test.link.closed && !closed[0], "9.999 s");
        test.timers.advance(1);
        Check.isTrue(test.link.closed && closed[0], "10 s");
        test.timers.advance(59_999);
        Check.isTrue(!test.child.stopped, "69.999 s");
        Check.equal(1, test.registry.count());
        test.timers.advance(1);
        Check.isTrue(test.child.stopped, "70 s");
        Check.equal(0, test.registry.count());
        Check.equal(0, test.timers.pending());
        Check.equal(null, test.link.last(SessionEnded.class));
    }

    public static void aLostConnectionCountsFromTheLastMessage() {
        SessionTest test = new SessionTest();
        test.child.open(57);
        test.session.heard(test.link);
        test.session.lost(test.link);
        test.timers.advance(69_999);
        Check.isTrue(!test.child.stopped, "held");
        test.timers.advance(1);
        Check.isTrue(test.child.stopped, "ended");
    }

    public static void theChildIsKeptAliveWhileHeld() {
        SessionTest test = new SessionTest();
        test.child.open(57);
        test.session.lost(test.link);
        int before = test.child.beats();
        test.timers.advance(60_000);
        Check.equal(before + 30, test.child.beats());
    }

    public static void resumeWithinTheHoldTimeKeepsTheDisplay() throws Exception {
        SessionTest test = new SessionTest();
        test.child.open(57);
        test.session.attachVideo(() -> {});
        test.session.lost(test.link);
        test.timers.advance(65_000);
        FakeLink second = new FakeLink();
        Check.isTrue(test.registry.open(Samples.request(Samples.ID), second) == test.session, "the same session");
        SessionOpened opened = second.last(SessionOpened.class);
        Check.isTrue(opened.resumed && opened.displayId == 57, "resumed");
        Check.equal(1, test.starter.children.size());

        VideoQueue video = test.session.attachVideo(() -> {});
        Check.equal(1, test.child.keyFrameRequests());
        test.child.events.videoFrame(2, false, new byte[1]);
        test.child.events.videoFrame(3, true, new byte[1]);
        Check.equal(CONFIG, type(video.take()));
        Check.equal(FRAME, type(video.take()));
        // The silence starts again from the resume.
        test.timers.advance(9_999);
        Check.isTrue(!second.closed, "9.999 s");
        test.timers.advance(1);
        Check.isTrue(second.closed, "10 s");
    }

    public static void afterTheHoldTimeADisplayIsNew() {
        SessionTest test = new SessionTest();
        test.child.open(57);
        test.session.lost(test.link);
        test.timers.advance(70_000);
        FakeLink second = new FakeLink();
        test.registry.open(Samples.request(Samples.ID), second);
        test.starter.last().open(58);
        SessionOpened opened = second.last(SessionOpened.class);
        Check.isTrue(!opened.resumed && opened.displayId == 58, "new");
    }

    public static void aNewPathReplacesTheOldOne() throws Exception {
        SessionTest test = new SessionTest();
        test.child.open(57);
        boolean[] closed = new boolean[1];
        VideoQueue old = test.session.attachVideo(() -> closed[0] = true);
        old.take();
        old.take();
        FakeLink second = new FakeLink();
        test.registry.open(Samples.request(Samples.ID), second);
        Check.isTrue(test.link.closed, "the old control connection closes at once");
        VideoQueue fresh = test.session.attachVideo(() -> {});
        test.child.events.videoFrame(2, false, new byte[1]);
        Check.isTrue(!closed[0], "the old video goes on until the key frame");
        Check.equal(FRAME, type(old.take()));
        test.child.events.videoFrame(3, true, new byte[1]);
        Check.isTrue(closed[0], "then it closes");
        Check.equal(CONFIG, type(fresh.take()));
        Check.equal(FRAME, type(fresh.take()));

        // Messages of the old connection no longer count.
        int before = test.child.keyFrameRequests();
        test.session.requestKeyFrame(test.link);
        test.timers.advance(9_000);
        test.session.heard(test.link);
        test.timers.advance(1_000);
        Check.isTrue(second.closed, "10 s after the last message of the new connection");
        test.registry.open(Samples.request(Samples.ID), second);
        test.session.lost(test.link);
        Check.equal(before, test.child.keyFrameRequests());
        test.child.events.deviceMessage(new byte[] {1, 0, 0, 0, 0, 0, 0, 0, 1});
        Check.isTrue(second.last(ScrcpyDevice.class) != null, "the new connection gets the device's messages");
    }

    public static void theFirstVideoConnectionNeedsNoSecondKeyFrame() throws Exception {
        SessionTest test = new SessionTest();
        test.child.open(57);
        test.child.events.videoFrame(2, false, new byte[1]);
        VideoQueue video = test.session.attachVideo(() -> {});
        Check.equal(CONFIG, type(video.take()));
        Check.equal(FRAME, type(video.take()));
        Check.equal(FRAME, type(video.take()));
        Check.equal(0, test.child.keyFrameRequests());
    }

    public static void reportsRunOnlyWithVideo() {
        SessionTest test = new SessionTest();
        test.child.open(57);
        test.ping(test.link, 3_000);
        Check.equal(null, test.link.last(LinkReport.class));
        VideoQueue video = test.session.attachVideo(() -> {});
        test.ping(test.link, 3_000);
        long reports = test.link.sent.stream().filter(message -> message instanceof LinkReport).count();
        Check.equal(3L, reports);
        LinkReport report = test.link.last(LinkReport.class);
        Check.isTrue(report.bitRate == 8_000_000 && report.droppedFrames == 1, "nobody read the queue");
        test.session.pauseVideo(test.link, true);
        test.ping(test.link, 3_000);
        test.session.pauseVideo(test.link, false);
        test.session.detachVideo(video);
        test.ping(test.link, 3_000);
        Check.equal(3L, test.link.sent.stream().filter(message -> message instanceof LinkReport).count());
    }

    public static void aPauseEndsWithAKeyFrame() throws Exception {
        SessionTest test = new SessionTest();
        test.child.open(57);
        VideoQueue video = test.session.attachVideo(() -> {});
        test.session.pauseVideo(test.link, true);
        test.child.events.videoFrame(2, false, new byte[] {42});
        test.session.pauseVideo(test.link, false);
        Check.equal(1, test.child.keyFrameRequests());
        video.take();
        video.take();
        test.child.events.videoFrame(3, true, new byte[] {43});
        byte[] next = video.take();
        Check.equal((byte) 43, next[next.length - 1]);
    }

    /** A packet of 20 ms in which every sample has this value. */
    private static byte[] sound(int sample) {
        byte[] pcm = new byte[3_840];
        for (int i = 0; i < pcm.length; i += 2) {
            pcm[i] = (byte) sample;
            pcm[i + 1] = (byte) (sample >> 8);
        }
        return pcm;
    }

    public static void silentSoundStopsAfterOneSecond() throws Exception {
        SessionTest test = new SessionTest();
        test.child.open(57);
        AudioQueue audio = test.session.attachAudio(() -> {});
        test.child.events.audioConfig(dev.mirror.link.LinkMessages.AudioCodec.PCM, new byte[0]);
        Check.equal(48, (int) audio.take()[1]);
        int[] silence = {0, 1, -1};
        for (int i = 0; i < 50; i++) {
            test.child.events.audioPacket(i, sound(silence[i % 3]));
            Check.equal((long) i, timeOf(audio.take()));
        }
        // From here on silence stays out. The next packet that arrives is the one with sound.
        for (int i = 50; i < 100; i++) test.child.events.audioPacket(i, sound(silence[i % 3]));
        byte[] start = sound(0);
        start[start.length - 2] = 2;
        test.child.events.audioPacket(100, start);
        byte[] message = audio.take();
        Check.equal(100L, timeOf(message));
        Check.equal(start, java.util.Arrays.copyOfRange(message, 20, message.length));
        // The second counts from the start again.
        test.child.events.audioPacket(101, sound(0));
        Check.equal(101L, timeOf(audio.take()));
        for (int sample : new int[] {2, -2, 256, -256, Short.MIN_VALUE}) {
            Check.isTrue(!SilenceFilter.isSilent(sound(sample)), "sample " + sample);
        }
    }

    /** AudioPacket: 8 bytes of header, then the time as u64. */
    private static long timeOf(byte[] message) {
        return java.nio.ByteBuffer.wrap(message).getLong(8);
    }

    public static void eightSessionsAndNoMore() {
        SessionTest test = new SessionTest();
        for (int i = 1; i < SessionRegistry.LIMIT; i++) {
            Check.isTrue(test.registry.open(Samples.request(new UUID(5, i)), new FakeLink()) != null, "session " + i);
        }
        FakeLink ninth = new FakeLink();
        Check.equal(null, test.registry.open(Samples.request(new UUID(5, 99)), ninth));
        Check.equal(ErrorCode.TOO_MANY_SESSIONS, ninth.failure);
        test.session.end(EndReason.CLOSED_BY_MAC);
        Check.isTrue(test.registry.open(Samples.request(new UUID(5, 99)), new FakeLink()) != null, "a place came free");
    }

    public static void stopEndsEverySession() {
        SessionTest test = new SessionTest();
        test.child.open(57);
        test.registry.open(Samples.request(new UUID(5, 1)), new FakeLink());
        test.registry.stop();
        Check.equal(EndReason.HELPER_STOPPING, test.link.last(SessionEnded.class).reason);
        for (FakeChild each : test.starter.children) Check.isTrue(each.stopped, "stopped");
        Check.equal(0, test.timers.pending());
        FakeLink late = new FakeLink();
        test.registry.open(Samples.request(new UUID(5, 2)), late);
        Check.equal(ErrorCode.HELPER_STOPPING, late.failure);
    }
}
