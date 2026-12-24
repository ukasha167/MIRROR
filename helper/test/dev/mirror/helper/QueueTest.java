package dev.mirror.helper;

/** Dropping, asking for key frames and closing. */
public final class QueueTest {
    private static final byte[] CONFIG = {1};
    private static final byte[] KEY = {2, 2};
    private static final byte[] FRAME = {3, 3, 3};

    private final FakeTimers clock = new FakeTimers();
    private int requests;
    private int closes;
    private final VideoQueue video = new VideoQueue(clock, () -> requests++, () -> closes++);

    public static void startsWithAKeyFrame() throws Exception {
        QueueTest test = new QueueTest();
        test.video.config(CONFIG);
        test.video.frame(FRAME, false);
        test.video.frame(KEY, true);
        Check.equal(CONFIG, test.video.take());
        Check.equal(KEY, test.video.take());
        Check.equal(1L, test.video.report().droppedFrames);
    }

    public static void aFastLinkLosesNothing() throws Exception {
        QueueTest test = new QueueTest();
        test.video.frame(KEY, true);
        for (int i = 0; i < 100; i++) {
            Check.isTrue(test.video.take() != null, "a frame waits");
            test.video.written();
            test.clock.advance(17);
            test.video.frame(FRAME, false);
        }
        Check.equal(0L, test.video.report().droppedFrames);
        Check.equal(0, test.requests);
    }

    public static void aSlowLinkDropsAndAsksOnceTheWriteEnds() throws Exception {
        QueueTest test = new QueueTest();
        test.video.frame(KEY, true);
        test.video.take(); // the write that hangs
        for (int i = 0; i < 20; i++) {
            test.clock.advance(17);
            test.video.frame(FRAME, false);
        }
        // Frames 1 to 15 waited until the first was 255 ms old. Frame 16 and later are not decodable.
        VideoQueue.Report report = test.video.report();
        Check.equal(20L, report.droppedFrames);
        Check.equal((long) KEY.length, report.queuedBytes);
        Check.equal(340L, report.oldestMs);
        Check.equal(0, test.requests);
        test.video.written();
        Check.equal(1, test.requests);
        test.video.written();
        Check.equal(1, test.requests);
        test.video.frame(FRAME, false);
        test.video.frame(KEY, true);
        Check.equal(KEY, test.video.take());
        Check.equal(21L, test.video.report().droppedFrames);
    }

    public static void aDropKeepsTheNewestConfig() throws Exception {
        QueueTest test = new QueueTest();
        byte[] newer = {9};
        test.video.config(CONFIG);
        test.video.frame(KEY, true);
        test.video.config(newer);
        test.clock.advance(251);
        test.video.check();
        Check.equal(1, test.requests);
        test.video.frame(KEY, true);
        Check.equal(newer, test.video.take());
        Check.equal(KEY, test.video.take());
    }

    public static void aFrameOf250MsStays() {
        QueueTest test = new QueueTest();
        test.video.frame(KEY, true);
        test.clock.advance(250);
        test.video.check();
        Check.equal(0L, test.video.report().droppedFrames);
        test.clock.advance(1);
        test.video.check();
        Check.equal(1L, test.video.report().droppedFrames);
    }

    public static void closeRunsOnce() throws Exception {
        QueueTest test = new QueueTest();
        test.video.frame(KEY, true);
        test.video.close();
        test.video.close();
        test.video.frame(KEY, true);
        Check.equal(null, test.video.take());
        Check.equal(1, test.closes);
    }

    public static void soundDropsOldPacketsAndKeepsTheConfig() throws Exception {
        FakeTimers clock = new FakeTimers();
        AudioQueue audio = new AudioQueue(clock, () -> {});
        audio.config(CONFIG);
        for (byte i = 0; i < 20; i++) {
            audio.packet(new byte[] {i});
            clock.advance(20);
        }
        Check.equal(CONFIG, audio.take());
        Check.equal(new byte[] {7}, audio.take()); // 240 ms before the last one
        audio.close();
        Check.equal(null, audio.take());
    }

    public static void messagesKeepTheirOrderAndLimit() throws Exception {
        MessageQueue queue = new MessageQueue(5);
        Check.isTrue(queue.offer(KEY) && queue.offer(FRAME), "5 bytes fit");
        Check.isTrue(!queue.offer(CONFIG), "6 do not");
        Check.equal(KEY, queue.take());
        queue.finish();
        Check.isTrue(!queue.offer(CONFIG), "nothing after finish()");
        Check.equal(FRAME, queue.take());
        Check.equal(null, queue.take());
    }

    public static void theStartBufferKeepsTheLastKeyFrame() throws Exception {
        QueueTest test = new QueueTest();
        StartBuffer buffer = new StartBuffer();
        buffer.frame(FRAME, false);
        buffer.frame(new byte[] {7}, true);
        buffer.frame(KEY, true);
        buffer.frame(FRAME, false);
        Check.isTrue(buffer.moveTo(test.video), "usable");
        Check.equal(KEY, test.video.take());
        Check.equal(FRAME, test.video.take());

        StartBuffer full = new StartBuffer();
        full.frame(KEY, true);
        full.frame(new byte[2 * 1024 * 1024], false);
        full.frame(FRAME, false);
        Check.isTrue(!full.moveTo(new VideoQueue(test.clock, () -> {}, () -> {})), "too much waited");
    }
}
