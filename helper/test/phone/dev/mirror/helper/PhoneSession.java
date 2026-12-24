package dev.mirror.helper;

import dev.mirror.link.LinkMessage;
import dev.mirror.link.LinkMessages.AudioCodec;
import dev.mirror.link.LinkMessages.Channel;
import dev.mirror.link.LinkMessages.CloseSession;
import dev.mirror.link.LinkMessages.LinkReport;
import dev.mirror.link.LinkMessages.OpenSession;
import dev.mirror.link.LinkMessages.Ping;
import dev.mirror.link.LinkMessages.RequestKeyFrame;
import dev.mirror.link.LinkMessages.ScrcpyControl;
import dev.mirror.link.LinkMessages.SessionEnded;
import dev.mirror.link.LinkMessages.SessionOpened;
import dev.mirror.link.LinkMessages.VideoCodec;
import dev.mirror.link.LinkMessages.VideoConfig;
import dev.mirror.link.LinkMessages.VideoFrame;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.util.UUID;

/** One session of the test client: pings like the Mac and counts what arrives. */
final class PhoneSession {
    /** APP names another one, for when Calculator is in use: a second display would take it away. */
    private static final String APP = System.getenv().getOrDefault("APP", "com.google.android.calculator");

    final UUID id;
    final TestMac.Link control;
    final SessionOpened opened;
    final double openedMs;
    TestMac.Link video;
    TestMac.Link audio;
    VideoConfig config;
    VideoFrame firstFrame;
    double firstFrameMs;
    /** The first frame is not counted. */
    volatile int frames;
    volatile int keyFrames;
    private final ByteArrayOutputStream recording = new ByteArrayOutputStream();
    volatile int soundPackets;
    volatile LinkReport report;
    volatile SessionEnded ended;
    volatile boolean controlClosed;
    volatile boolean pinging = true;

    PhoneSession(TestMac mac, UUID id, AudioCodec sound) throws Exception {
        this.id = id;
        control = mac.control();
        long start = System.nanoTime();
        control.send(new OpenSession(id, 1080, 2340, 420, 60, true, VideoCodec.H265, 8_000_000, sound, APP));
        startPings();
        opened = control.next(SessionOpened.class);
        openedMs = (System.nanoTime() - start) / 1e6;
        control.socket.setSoTimeout(0);
        Threads.start("control", this::readControl);

        video = mac.open(Channel.VIDEO, id);
        config = video.next(VideoConfig.class);
        firstFrame = video.next(VideoFrame.class);
        firstFrameMs = (System.nanoTime() - start) / 1e6;
        if (!firstFrame.keyFrame) throw new IOException("the first frame is not a key frame");
        record(config.parameterSets);
        record(firstFrame.data);
        video.socket.setSoTimeout(0);
        Threads.start("video", this::readVideo);
        if (sound != AudioCodec.NONE) {
            audio = mac.open(Channel.AUDIO, id);
            audio.socket.setSoTimeout(0);
            Threads.start("sound", this::readSound);
        }
    }

    private void startPings() {
        Threads.start("pings", () -> {
            try {
                for (long i = 0; pinging; i++) {
                    control.send(new Ping(i, System.nanoTime() / 1000));
                    Thread.sleep(500);
                }
            } catch (IOException | InterruptedException e) {
                // The connection closed.
            }
        });
    }

    private void readControl() {
        try {
            for (LinkMessage message = control.reader.next(); message != null; message = control.reader.next()) {
                if (message instanceof LinkReport) report = (LinkReport) message;
                if (message instanceof SessionEnded) ended = (SessionEnded) message;
            }
        } catch (IOException e) {
            // Closed.
        }
        controlClosed = true;
    }

    private void readVideo() {
        try {
            for (LinkMessage message = video.reader.next(); message != null; message = video.reader.next()) {
                if (message instanceof VideoConfig) record(((VideoConfig) message).parameterSets);
                if (!(message instanceof VideoFrame)) continue;
                VideoFrame frame = (VideoFrame) message;
                record(frame.data);
                frames++;
                if (frame.keyFrame) keyFrames++;
            }
        } catch (IOException e) {
            // Closed.
        }
    }

    private void readSound() {
        try {
            for (LinkMessage message = audio.reader.next(); message != null; message = audio.reader.next()) soundPackets++;
        } catch (IOException e) {
            // Closed.
        }
    }

    /** A tap at a place given in percent of the width and height. */
    void tap(int x, int y) throws IOException {
        control.send(new ScrcpyControl(touch(0, x, y, 0xffff)));
        control.send(new ScrcpyControl(touch(1, x, y, 0)));
    }

    private byte[] touch(int action, int x, int y, int pressure) {
        return ByteBuffer.allocate(32).put((byte) 2).put((byte) action).putLong(-2)
            .putInt(opened.width * x / 100).putInt(opened.height * y / 100).putShort((short) opened.width).putShort((short) opened.height)
            .putShort((short) pressure).putInt(0).putInt(0).array();
    }

    /** Asks the encoder for a key frame and waits for it. */
    void refresh() throws Exception {
        int before = keyFrames;
        control.send(new RequestKeyFrame());
        for (int i = 0; i < 60; i++) {
            if (keyFrames > before) return;
            Thread.sleep(50);
        }
        throw new IOException("no key frame within 3 s");
    }

    /** Everything so far as an H.265 file. */
    synchronized byte[] recording() {
        return recording.toByteArray();
    }

    private synchronized void record(byte[] data) {
        recording.write(data, 0, data.length);
    }

    void closeSession() throws IOException {
        control.send(new CloseSession(id));
    }

    /** As if the network went away: no goodbye. */
    void drop() throws IOException {
        pinging = false;
        control.socket.close();
        video.socket.close();
        if (audio != null) audio.socket.close();
    }
}
