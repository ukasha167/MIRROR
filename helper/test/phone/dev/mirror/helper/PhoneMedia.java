package dev.mirror.helper;

import dev.mirror.link.LinkMessages.AudioCodec;
import dev.mirror.link.LinkMessages.RequestKeyFrame;
import dev.mirror.link.LinkMessages.ScrcpyControl;
import dev.mirror.link.LinkMessages.SetBitRate;
import dev.mirror.link.LinkMessages.SetVideoPaused;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;
import java.util.UUID;

/** Checks bit rate, key frames and pauses on a real phone, with a list that scrolls in Settings. */
final class PhoneMedia {
    private static final String APP = "com.android.settings";
    private static final int WIDTH = 1080;

    private final TestMac mac;
    private final Path work;
    private PhoneSession session;
    private String child;

    PhoneMedia(TestMac mac, Path work) {
        this.mac = mac;
        this.work = work;
    }

    void run() throws Exception {
        UUID id = UUID.randomUUID();
        session = open(id);
        child = PhoneCheck.shell("pgrep -f '[c]leanup=false client_timeout=10 audio_codec=raw'").trim();
        Check.isTrue(child.matches("[0-9]+"), "one scrcpy-server with sound, found: " + child);
        Thread.sleep(4_000);

        double still = cpu(10_000);
        Touches.Scroll scrolling = session.touches.scroll(10_500);
        double moving = cpu(10_000);
        scrolling.finish();
        pause(true);
        Thread.sleep(500);
        double paused = cpu(10_000);
        resume("after 10 s");
        // Reading the sound takes about 4%. In silence(), without it, the limit is 1%.
        Check.isTrue(paused < 7, "scrcpy-server takes " + paused + "% while paused");
        PhoneCheck.ok(String.format("scrcpy-server takes %.1f%% of a core still, %.1f%% scrolling, %.1f%% paused", still, moving, paused));

        bitRates();
        keyFrames();
        pauses();
        silence(id);
        session.closeSession();
        PhoneCheck.until("SessionEnded", 3_000, () -> session.ended != null);
        soundInAPause();
    }

    private PhoneSession open(UUID id) throws Exception {
        PhoneSession opened = new PhoneSession(mac, id, AudioCodec.PCM, APP);
        opened.keepsVideo = false;
        return opened;
    }

    /** Percent of one core that scrcpy-server takes during this time. */
    private double cpu(long ms) throws Exception {
        long before = ticks();
        long start = System.nanoTime();
        Thread.sleep(ms);
        // A tick is 10 ms.
        return (ticks() - before) * 1e9 / (System.nanoTime() - start);
    }

    private long ticks() throws Exception {
        String stat = PhoneCheck.shell("cat /proc/" + child + "/stat");
        String[] fields = stat.substring(stat.lastIndexOf(')') + 2).split(" ");
        return Long.parseLong(fields[11]) + Long.parseLong(fields[12]);
    }

    private void pause(boolean on) throws Exception {
        session.control.send(new SetVideoPaused(on));
    }

    private void bitRates() throws Exception {
        int[] wanted = {2_000_000, 16_000_000, 2_000_000, 16_000_000};
        Touches.Scroll scrolling = session.touches.scroll(wanted.length * 8_000);
        long[] measured = new long[wanted.length];
        for (int i = 0; i < wanted.length; i++) {
            session.control.send(new SetBitRate(wanted[i]));
            // The encoder takes a lower rate at once, but needs seconds to use a much higher one.
            Thread.sleep(3_000);
            long start = System.nanoTime();
            Thread.sleep(5_000);
            for (PhoneSession.Arrival each : session.since(start)) measured[i] += each.bytes;
            measured[i] /= 5;
            Check.equal((long) wanted[i], session.report.bitRate);
        }
        scrolling.finish();
        String all = "at 2, 16, 2 and 16 Mbit/s: " + Arrays.toString(measured) + " bytes per second";
        long low = Math.max(measured[0], measured[2]);
        Check.isTrue(low < 300_000 && measured[1] > low && measured[3] > 2 * low, all);
        PhoneCheck.ok("SetBitRate while scrolling, " + all);
    }

    private void keyFrames() throws Exception {
        List<Double> still = new ArrayList<>();
        for (int i = 0; i < 10; i++) {
            // The encoder repeats the last frame for a second. After that the picture is still.
            Thread.sleep(2_000);
            still.add(keyFrame());
        }
        Touches.Scroll scrolling = session.touches.scroll(11_000);
        List<Double> moving = new ArrayList<>();
        for (int i = 0; i < 10; i++) {
            Thread.sleep(1_000);
            moving.add(keyFrame());
        }
        scrolling.finish();
        PhoneCheck.print("RequestKeyFrame to key frame, still picture", still);
        PhoneCheck.print("RequestKeyFrame to key frame, moving picture", moving);
        Check.isTrue(Collections.max(still) < 1_000 && Collections.max(moving) < 1_000, "within 1 s");
        PhoneCheck.ok("each RequestKeyFrame brought a key frame");
    }

    private double keyFrame() throws Exception {
        long start = System.nanoTime();
        session.control.send(new RequestKeyFrame());
        return session.keyFrameAfter(start);
    }

    /** Ends a pause. Parameter sets and a key frame have to come first. */
    private double resume(String when) throws Exception {
        long start = System.nanoTime();
        pause(false);
        double ms = session.keyFrameAfter(start);
        List<PhoneSession.Arrival> first = session.since(start);
        // Frames that were on their way when a short pause began. decode() proves that none is missing.
        while (first.size() > 1 && !first.get(0).isConfig && !first.get(0).isKeyFrame) first.remove(0);
        Check.isTrue(first.get(0).isConfig && first.get(1).isKeyFrame, "resume " + when + " starts with parameter sets and a key frame");
        return ms;
    }

    private void pauses() throws Exception {
        Touches.Scroll scrolling = session.touches.scroll(4_000);
        Thread.sleep(1_000);
        pause(true);
        Thread.sleep(300);
        long quiet = System.nanoTime();
        scrolling.finish();
        Check.equal(0, session.since(quiet).size());
        double ms = resume("after a scroll");
        PhoneCheck.ok(String.format("no picture arrives while paused, though the list scrolls. Resumed in %.0f ms", ms));

        pause(true);
        Thread.sleep(300);
        session.restartRecording();
        resume("before the pairs");
        scrolling = session.touches.scroll(9_000);
        List<Double> pairs = new ArrayList<>();
        for (int i = 0; i < 20; i++) {
            pause(true);
            Thread.sleep(new int[] {0, 0, 10, 30, 60, 100, 200}[i % 7]);
            pairs.add(resume("in pair " + i));
            Thread.sleep(150);
        }
        scrolling.finish();
        session.keepsVideo = false;
        decode(session.recording());
        PhoneCheck.print("20 pairs of pause and resume, resume to key frame", pairs);

        PhoneCheck.ok("ffmpeg decodes the video of the 20 pairs without an error");

        int width = WIDTH;
        for (int delay : new int[] {0, 20, 60, 120, 200, 300}) {
            width = width == WIDTH ? 1400 : WIDTH;
            session.control.send(new ScrcpyControl(ByteBuffer.allocate(5).put((byte) 21)
                .putShort((short) width).putShort((short) (width == WIDTH ? 2340 : 1000)).array()));
            Thread.sleep(delay);
            pause(true);
            Thread.sleep(700);
            quiet = System.nanoTime();
            Thread.sleep(500);
            Check.equal(0, session.since(quiet).size());
            resume(delay + " ms after a resize");
            int shown = session.since(quiet).get(0).width;
            Check.isTrue(shown == width, "the picture is " + shown + " wide after a resize to " + width);
        }
        PhoneCheck.ok("a pause 0 to 300 ms after a resize, 6 times: resumed with the new size");
    }

    /** Silence shows it without a sound: the helper leaves silent PCM out, but no silent Opus. */
    private void soundInAPause() throws Exception {
        session = new PhoneSession(mac, UUID.randomUUID(), AudioCodec.OPUS, APP);
        session.keepsVideo = false;
        Thread.sleep(2_000);
        pause(true);
        Thread.sleep(1_000);
        long quiet = System.nanoTime();
        int before = session.soundPackets;
        Thread.sleep(5_000);
        int packets = session.soundPackets - before;
        Check.equal(0, session.since(quiet).size());
        // One packet holds 20 ms.
        Check.isTrue(packets > 200 && packets < 300, packets + " sound packets in 5 s of a paused picture");
        session.closeSession();
        PhoneCheck.until("SessionEnded", 3_000, () -> session.ended != null);
        PhoneCheck.ok(packets + " sound packets in 5 s while the picture is paused");
    }

    /** A frame that refers to one that was left out makes ffmpeg report an error. */
    private void decode(byte[] video) throws Exception {
        Path file = work.resolve("pairs.h265");
        Files.write(file, video);
        Process ffmpeg = new ProcessBuilder("ffmpeg", "-v", "error", "-i", file.toString(), "-f", "null", "-")
            .redirectErrorStream(true).start();
        String errors = new String(ffmpeg.getInputStream().readAllBytes(), StandardCharsets.UTF_8);
        Check.isTrue(ffmpeg.waitFor() == 0 && errors.isEmpty(), "ffmpeg: " + errors);
        Files.delete(file);
    }

    /** Silence: 10 s as before, then a pause until the Mac is back. */
    private void silence(UUID id) throws Exception {
        long display = session.opened.displayId;
        session.drop();
        Thread.sleep(5_000);
        double before = cpu(3_000);
        Thread.sleep(3_500);
        double held = cpu(20_000);
        Check.isTrue(held < 1 && held < before, "scrcpy-server takes " + before + "% before, and " + held + "% in the hold");
        session = open(id);
        Check.isTrue(session.opened.resumed && session.opened.displayId == display, "the same display");
        Check.isTrue(session.firstFrame.keyFrame, "a key frame first");
        PhoneCheck.ok(String.format("silent Mac: %.1f%% of a core before 10 s, %.1f%% after. Resumed after 32 s, key frame after %.0f ms",
            before, held, session.firstFrameMs));
    }
}
