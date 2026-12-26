package dev.mirror.helper;

import dev.mirror.link.LinkMessages.AudioCodec;
import dev.mirror.link.LinkMessages.VideoCodec;
import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.DataOutputStream;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

/** Reading and writing scrcpy's own formats. */
public final class ScrcpyTest {
    /** Writes down each event as text. */
    private static final class Events implements ChildListener {
        final List<String> seen = new ArrayList<>();

        @Override public void displayOpened(int id) { seen.add("display " + id); }
        @Override public void videoSize(int w, int h) { seen.add("size " + w + "x" + h); }
        @Override public void videoConfig(byte[] sets) { seen.add("config " + Arrays.toString(sets)); }
        @Override public void videoFrame(long time, boolean key, byte[] data) { seen.add("frame " + time + " " + key + " " + Arrays.toString(data)); }
        @Override public void audioConfig(AudioCodec codec, byte[] setup) { seen.add("sound " + codec + " " + Arrays.toString(setup)); }
        @Override public void audioPacket(long time, byte[] data) { seen.add("packet " + time + " " + Arrays.toString(data)); }
        @Override public void deviceMessage(byte[] message) { seen.add("device " + Arrays.toString(message)); }
        @Override public void ended(String why) { seen.add("ended"); }
    }

    private interface Writing {
        void run(DataOutputStream out) throws Exception;
    }

    private static ByteArrayInputStream stream(Writing writing) throws Exception {
        ByteArrayOutputStream bytes = new ByteArrayOutputStream();
        writing.run(new DataOutputStream(bytes));
        return new ByteArrayInputStream(bytes.toByteArray());
    }

    private static void packet(DataOutputStream out, long first, byte... data) throws Exception {
        out.writeLong(first);
        out.writeInt(data.length);
        out.write(data);
    }

    public static void video() throws Exception {
        Events events = new Events();
        ScrcpyVideoReader.read(stream(out -> {
            out.write(new byte[64]);
            out.writeInt(0x68323635);
            out.writeInt(0x80000001);
            out.writeInt(1080);
            out.writeInt(2340);
            packet(out, 1L << 62, (byte) 1, (byte) 2);
            packet(out, 1L << 61 | 5_000_000_000L, (byte) 3);
            packet(out, 5_000_016_667L, (byte) 4);
            out.writeInt(0); // cut off in the middle of a header
        }), VideoCodec.H265, events);
        Check.equal(Arrays.asList("size 1080x2340", "config [1, 2]", "frame 5000000000 true [3]",
            "frame 5000016667 false [4]"), events.seen);
    }

    public static void videoRefusesWhatItDoesNotExpect() {
        Check.fails("video codec", () -> ScrcpyVideoReader.read(stream(out -> {
            out.write(new byte[64]);
            out.writeInt(0x68323634);
        }), VideoCodec.H265, new Events()));
        Check.fails("Expected at most", () -> ScrcpyVideoReader.read(stream(out -> {
            out.write(new byte[64]);
            out.writeInt(0x68323634);
            out.writeLong(0);
            out.writeInt(0x7fffffff);
        }), VideoCodec.H264, new Events()));
        Check.fails("a picture of 0 x 5", () -> ScrcpyVideoReader.read(stream(out -> {
            out.write(new byte[64]);
            out.writeInt(0x68323634);
            out.writeInt(0x80000000);
            out.writeInt(0);
            out.writeInt(5);
        }), VideoCodec.H264, new Events()));
    }

    public static void sound() throws Exception {
        Events pcm = new Events();
        ScrcpyAudioReader.read(stream(out -> {
            out.writeInt(0x00726177);
            packet(out, 7, (byte) 9);
        }), AudioCodec.PCM, pcm);
        Check.equal(Arrays.asList("sound PCM []", "packet 7 [9]"), pcm.seen);

        Events opus = new Events();
        ScrcpyAudioReader.read(stream(out -> {
            out.writeInt(0x6f707573);
            packet(out, 1L << 62, (byte) 8);
            packet(out, 1L << 61 | 7, (byte) 9);
        }), AudioCodec.OPUS, opus);
        Check.equal(Arrays.asList("sound OPUS [8]", "packet 7 [9]"), opus.seen);

        Events none = new Events();
        ScrcpyAudioReader.read(stream(out -> out.writeInt(0)), AudioCodec.PCM, none);
        Check.equal(Arrays.asList("sound NONE []"), none.seen);
        Check.fails("sound codec", () -> ScrcpyAudioReader.read(stream(out -> out.writeInt(5)), AudioCodec.PCM, new Events()));
    }

    public static void deviceMessages() throws Exception {
        Events events = new Events();
        byte[] all = {0, 0, 0, 0, 2, 'h', 'i', 1, 0, 0, 0, 0, 0, 0, 0, 5, 2, 0, 1, 0, 1, 77};
        ScrcpyDeviceReader.read(new ByteArrayInputStream(all), events);
        Check.equal(Arrays.asList("device [0, 0, 0, 0, 2, 104, 105]", "device [1, 0, 0, 0, 0, 0, 0, 0, 5]",
            "device [2, 0, 1, 0, 1, 77]"), events.seen);
        Check.fails("Expected at most", () -> ScrcpyDeviceReader.read(
            new ByteArrayInputStream(new byte[] {0, -1, -1, -1, -1}), new Events()));
        Check.fails("type 9", () -> ScrcpyDeviceReader.read(new ByteArrayInputStream(new byte[] {9}), new Events()));
    }

    private static byte[] control(int size, int... start) {
        byte[] message = new byte[size];
        for (int i = 0; i < start.length; i++) message[i] = (byte) start[i];
        return message;
    }

    public static void controlMessagesWithTheRightSizePass() {
        byte[] clipboard = control(16, 9);
        clipboard[13] = 2;
        for (byte[] good : new byte[][] {control(14, 0), control(7, 1, 0, 0, 0, 2), control(32, 2), control(21, 3),
                control(2, 4), control(1, 5), clipboard, control(2, 10), control(14, 12, 0, 1, 0, 0, 0, 0, 2, 'a', 'b', 0, 2),
                control(7, 13, 0, 1, 0, 2), control(3, 14), control(1, 17), control(5, 21), control(1, 127),
                ControlMessages.startApp("a.b"), control(6, 16, 4, '+', 'a', '.', 'b')}) {
            Check.equal(null, ControlMessages.problem(good));
        }
    }

    public static void otherControlMessagesAreRefused() {
        for (byte[] bad : new byte[][] {control(0), control(31, 2), control(33, 2), control(2, 17), control(3, 1),
                control(5, 1, 0xff, 0xff, 0xff, 0xff), control(5, 1, 0, 0, 0, 1), control(1, 23), control(1, 200),
                // The helper's own: a Mac that sent them would leave it with a wrong idea of its child.
                control(30, 120), control(30, 121), control(7, 123), control(5, 124), control(1, 125), control(2, 126),
                control(10, 12, 0, 1, 0, 0, 0, 0, 5), control(6, 16, 4, '?', 'a', '.', 'b'), control(1, 16),
                control((1 << 18) + 1, 1)}) {
            Check.isTrue(ControlMessages.problem(bad) != null, Arrays.toString(Arrays.copyOf(bad, Math.min(bad.length, 12))));
        }
        Check.fails("not a package name", () -> ControlMessages.startApp("x y"));
    }

    public static void messagesOfOurFork() {
        Check.equal(new byte[] {123, 0x02, (byte) 0xa2, 0x05, (byte) 0xb6, 0x01, 0x06}, ControlMessages.resizeDisplay(674, 1462, 262));
        Check.equal(new byte[] {124, 0, 0x7a, 0x12, 0}, ControlMessages.setVideoBitRate(8_000_000));
        Check.equal(new byte[] {125}, ControlMessages.requestKeyFrame());
        Check.equal(new byte[] {126, 1}, ControlMessages.setCapturePaused(true, false));
        Check.equal(new byte[] {126, 2}, ControlMessages.setCapturePaused(false, true));
        Check.equal(new byte[] {126, 3}, ControlMessages.setCapturePaused(true, true));
        Check.equal(new byte[] {126, 0}, ControlMessages.setCapturePaused(false, false));
        Check.equal(new byte[] {127}, ControlMessages.heartbeat());
    }

    public static void commandAndDisplayLine() {
        List<String> command = ScrcpyArguments.command(
            SessionRequest.of(Samples.open(Samples.ID, 1080, 2340, "com.google.android.calculator")), "4d520001");
        for (String part : new String[] {"scid=4d520001", "new_display=1080x2340/420", "audio=true", "audio_codec=raw", "audio_source=playback", "audio_switch=true",
                "video_codec=h265", "client_timeout=10", "vd_system_decorations=false", "vd_home=true"}) {
            Check.isTrue(command.contains(part), part);
        }
        Check.isTrue(!command.toString().contains("calculator"), "the app's name stays out of the command");
        Check.equal(57, ScrcpyArguments.displayId("[server] INFO: New display: 1080x2340/420 (id=57)"));
        Check.equal(-1, ScrcpyArguments.displayId("[server] INFO: Device: [Google] (id=5)"));
        Check.equal(-1, ScrcpyArguments.displayId("New display: (id=x)"));
        Check.equal(-1, ScrcpyArguments.displayId("New display: (id="));
    }
}
