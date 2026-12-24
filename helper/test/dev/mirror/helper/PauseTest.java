package dev.mirror.helper;

import dev.mirror.link.LinkMessages.AudioCodec;
import dev.mirror.link.LinkMessages.LinkReport;

/** What a session tells its child about bit rate, key frames and pauses. */
public final class PauseTest {
    private static final int CONFIG = 32;
    private static final int FRAME = 33;

    private final FakeTimers timers = new FakeTimers();
    private final FakeChild.Starter starter = new FakeChild.Starter();
    private final SessionRegistry registry = new SessionRegistry(timers, starter, new FakeHome(), new FakeTasks(),
        new TaskWorkers(Runnable::run, Runnable::run));
    private final FakeLink link = new FakeLink();
    private final Session session = registry.open(Samples.request(Samples.ID), link);
    private final FakeChild child = starter.last();

    /** The next message of the queue: its type, and the last byte, which names the frame. */
    private static String next(VideoQueue queue) throws Exception {
        byte[] message = queue.take();
        return (message[1] == CONFIG ? "config " : message[1] == FRAME ? "frame " : "? ") + message[message.length - 1];
    }

    private void frame(int name, boolean keyFrame) {
        child.events.videoFrame(name, keyFrame, new byte[] {(byte) name});
    }

    /** Opens the display and takes the first messages of a video connection. */
    private VideoQueue openVideo() throws Exception {
        child.open(57);
        VideoQueue video = session.attachVideo(() -> {});
        Check.equal("config 3", next(video));
        Check.equal("frame 10", next(video));
        return video;
    }

    public static void theBitRateReachesTheChildAndTheReport() throws Exception {
        PauseTest test = new PauseTest();
        test.openVideo();
        test.session.setBitRate(test.link, 3_000_000);
        Check.equal(3_000_000, test.child.bitRate());
        test.timers.advance(1_000);
        Check.equal(3_000_000L, test.link.last(LinkReport.class).bitRate);
        test.session.setBitRate(test.link, 3_000_000);
        Check.equal(1, test.child.count(124));
        test.session.setBitRate(new FakeLink(), 9_000_000);
        Check.equal(3_000_000, test.child.bitRate());
    }

    public static void aPauseStopsTheChildAndEndsWithAKeyFrame() throws Exception {
        PauseTest test = new PauseTest();
        VideoQueue video = test.openVideo();
        test.session.pauseVideo(test.link, true);
        test.session.pauseVideo(test.link, true);
        Check.equal("1", test.child.pauses());
        // Frames that were on their way, before and after the end of the pause.
        test.frame(42, false);
        test.session.requestKeyFrame(test.link);
        test.session.pauseVideo(test.link, false);
        test.frame(43, false);
        test.child.events.videoConfig(new byte[] {4});
        test.frame(44, true);
        test.frame(45, false);
        Check.equal("10", test.child.pauses());
        Check.equal(0, test.child.keyFrameRequests());
        Check.equal("config 4", next(video));
        Check.equal("frame 44", next(video));
        Check.equal("frame 45", next(video));
    }

    public static void theChildGetsBeatsWhilePaused() throws Exception {
        PauseTest test = new PauseTest();
        test.openVideo();
        test.session.pauseVideo(test.link, true);
        int before = test.child.beats();
        for (int i = 0; i < 60; i++) {
            test.session.heard(test.link);
            test.timers.advance(1_000);
        }
        Check.equal(before + 30, test.child.beats());
        Check.equal("1", test.child.pauses());
    }

    /** Music in a covered window goes on, and stops when the Mac is gone. */
    public static void aPausedPictureKeepsItsSound() throws Exception {
        PauseTest test = new PauseTest();
        test.openVideo();
        test.session.pauseVideo(test.link, true);
        Check.equal("1", test.child.pauses());
        test.session.lost(test.link);
        test.timers.advance(10_000);
        Check.equal("13", test.child.pauses());
        FakeLink second = new FakeLink();
        test.registry.open(Samples.request(Samples.ID), second);
        // The picture stays paused until its own connection is back or the Mac asks for it.
        test.session.attachAudio(() -> {});
        Check.equal("131", test.child.pauses());
        test.session.pauseVideo(second, false);
        Check.equal("1310", test.child.pauses());
    }

    public static void silencePausesAfterTenSeconds() throws Exception {
        PauseTest test = new PauseTest();
        test.openVideo();
        test.session.lost(test.link);
        test.timers.advance(9_999);
        Check.equal("", test.child.pauses());
        test.timers.advance(1);
        Check.equal("3", test.child.pauses());
        FakeLink second = new FakeLink();
        test.registry.open(Samples.request(Samples.ID), second);
        Check.equal("3", test.child.pauses());
        VideoQueue video = test.session.attachVideo(() -> {});
        Check.equal("30", test.child.pauses());
        Check.equal(0, test.child.keyFrameRequests());
        test.child.events.videoConfig(new byte[] {5});
        test.frame(50, true);
        Check.equal("config 3", next(video));
        Check.equal("config 5", next(video));
        Check.equal("frame 50", next(video));
    }

    public static void soundAloneEndsTheSilence() throws Exception {
        PauseTest test = new PauseTest();
        test.openVideo();
        test.timers.advance(10_000);
        Check.equal("3", test.child.pauses());
        test.registry.open(Samples.request(Samples.ID), new FakeLink());
        test.child.events.audioConfig(AudioCodec.PCM, new byte[0]);
        test.session.attachAudio(() -> {});
        Check.equal("30", test.child.pauses());
        test.session.attachVideo(() -> {});
        Check.equal(1, test.child.keyFrameRequests());
    }

    /** The first video connection comes late: old frames must not reach it. */
    public static void aLateFirstConnectionStartsWithTheNewPicture() throws Exception {
        PauseTest test = new PauseTest();
        test.child.open(57);
        test.timers.advance(10_000);
        test.registry.open(Samples.request(Samples.ID), new FakeLink());
        VideoQueue video = test.session.attachVideo(() -> {});
        test.frame(60, true);
        Check.equal("config 3", next(video));
        Check.equal("frame 60", next(video));
        Check.equal("30", test.child.pauses());
        Check.equal(0, test.child.keyFrameRequests());
    }

    /** The old connection closes when the new one has its key frame. A pause must not stop that. */
    public static void aPauseWaitsForTheKeyFrameOfANewConnection() throws Exception {
        PauseTest test = new PauseTest();
        test.openVideo();
        test.session.pauseVideo(test.link, true);
        VideoQueue fresh = test.session.attachVideo(() -> {});
        Check.equal("10", test.child.pauses());
        test.session.pauseVideo(test.link, true);
        Check.equal("10", test.child.pauses());
        test.frame(70, true);
        Check.equal("101", test.child.pauses());
        test.frame(71, false);
        Check.equal("config 3", next(fresh));
        Check.equal("frame 70", next(fresh));
        test.session.pauseVideo(test.link, false);
        test.frame(72, true);
        Check.equal("frame 72", next(fresh));
    }

    /** A paused child would never tell its size, and the session could not open. */
    public static void aPauseWaitsForTheFirstParameterSets() {
        PauseTest test = new PauseTest();
        test.session.pauseVideo(test.link, true);
        Check.equal("", test.child.pauses());
        test.child.open(57);
        Check.equal("1", test.child.pauses());
        test.session.attachVideo(() -> {});
        Check.equal("10", test.child.pauses());
    }
}
