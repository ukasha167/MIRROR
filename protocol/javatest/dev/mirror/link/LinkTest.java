package dev.mirror.link;

import dev.mirror.link.LinkException.Kind;
import dev.mirror.link.LinkMessages.Channel;
import dev.mirror.link.LinkMessages.Side;
import dev.mirror.link.LinkMessages.Type;
import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.ByteBuffer;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Arrays;
import java.util.EnumMap;
import java.util.Map;
import java.util.Random;
import java.util.UUID;

/** Tests of the Java codec without a test library. protocol/test.sh runs it. */
public final class LinkTest {
    private interface Test {
        void run() throws Exception;
    }

    private static final int OPTIONAL = 1;
    private static final int UNKNOWN = 999;
    private static final UUID ID = new UUID(0x8182838485868788L, 0x898a8b8c8d8e8f90L);

    private static final Map<Type, byte[]> golden = new EnumMap<>(Type.class);
    private static int failures;

    public static void main(String[] arguments) throws IOException {
        for (String line : Files.readAllLines(Path.of(arguments[0]))) {
            if (line.startsWith("#")) continue;
            String[] parts = line.split(" ");
            byte[] frame = unhex(parts[1]);
            golden.put(Type.of(ByteBuffer.wrap(frame).getShort()), frame);
        }

        test("golden frames cover every message and encode to the same bytes", LinkTest::goldenFrames);
        test("golden values", LinkTest::goldenValues);
        test("one byte at a time", LinkTest::oneByteAtATime);
        test("a stream that ends at every position", LinkTest::cutAtEveryPosition);
        test("limits when reading", LinkTest::readLimits);
        test("limits when writing", LinkTest::writeLimits);
        test("short and longer payloads", LinkTest::payloadLengths);
        test("bad field values", LinkTest::badValues);
        test("unknown types", LinkTest::unknownTypes);
        test("an older reader may skip each message of a newer minor version", LinkTest::newerMessages);
        test("wrong side and wrong channel", LinkTest::wrongPlace);
        test("Welcome and a video message in one read", LinkTest::openBetweenMessages);
        test("random damage", LinkTest::fuzz);

        if (failures > 0) {
            System.out.println(failures + " failed");
            System.exit(1);
        }
        System.out.println("all passed");
    }

    private static void goldenFrames() throws IOException {
        for (Type type : Type.values()) {
            byte[] frame = golden.get(type);
            check(frame != null, "no golden frame for " + type);
            LinkMessage message = readOne(type, frame);
            check(message.type() == type, type + " became " + message.type());
            check(Arrays.equals(message.frame(), frame), type + " encodes to other bytes");
            LinkMessage again = readOne(type, message.frame());
            check(message.equals(again) && message.hashCode() == again.hashCode(), type + " round trip");
        }
    }

    /** Written by hand, so an error that reading and writing share cannot hide. */
    private static void goldenValues() throws IOException {
        String text = "Pixel \u00e9 \ud83d\udcf1";
        equal(readOne(Type.HELLO), new LinkMessages.Hello(0x81, 0x82, Channel.FILES,
            new UUID(0x838485868788898aL, 0x8b8c8d8e8f909192L), text));
        equal(readOne(Type.OPEN_SESSION), new LinkMessages.OpenSession(ID, 0x9192, 0x9394, 0x9596, 0x97, true,
            LinkMessages.VideoCodec.H265, 0x98999a9bL, LinkMessages.AudioCodec.OPUS, text));
        equal(readOne(Type.VIDEO_FRAME), new LinkMessages.VideoFrame(0x8182838485868788L, true,
            unhex("898a8b8c8d")));
    }

    private static void oneByteAtATime() throws IOException {
        for (Type type : Type.values()) {
            byte[] frame = golden.get(type);
            InputStream slow = new ByteArrayInputStream(frame) {
                @Override public synchronized int read(byte[] buffer, int offset, int length) {
                    return super.read(buffer, offset, Math.min(length, 1));
                }
            };
            FrameReader reader = reader(slow, type);
            check(Arrays.equals(reader.next().frame(), frame), type + " differs");
            check(reader.next() == null, "expected the end of the stream");
        }
    }

    private static void cutAtEveryPosition() throws IOException {
        for (Type type : Type.values()) {
            byte[] frame = golden.get(type);
            for (int size = 1; size < frame.length; size++) {
                byte[] part = Arrays.copyOf(frame, size);
                fails(Kind.CLOSED_INSIDE_FRAME, () -> readOne(type, part));
            }
        }
        byte[] skipped = Arrays.copyOf(frame(UNKNOWN, OPTIONAL, new byte[20]), 15);
        fails(Kind.CLOSED_INSIDE_FRAME, () -> readOne(Type.PING, skipped));
    }

    private static void readLimits() throws IOException {
        // A longer payload is allowed, so padding brings a message to the exact limit.
        readOne(Type.HELLO, padded(Type.HELLO, 4096));
        readOne(Type.PING, padded(Type.PING, 1 << 20));
        readOne(Type.VIDEO_FRAME, padded(Type.VIDEO_FRAME, 8 << 20));
        readOne(Type.AUDIO_PACKET, padded(Type.AUDIO_PACKET, 64 << 10));
        // Only a header arrives, so the reader has to refuse it before the payload.
        fails(Kind.PAYLOAD_TOO_LARGE, () -> readOne(Type.HELLO, header(Type.HELLO.value, 0, 4097)));
        fails(Kind.PAYLOAD_TOO_LARGE, () -> readOne(Type.PING, header(Type.PING.value, 0, (1 << 20) + 1)));
        fails(Kind.PAYLOAD_TOO_LARGE, () -> readOne(Type.VIDEO_FRAME, header(Type.VIDEO_FRAME.value, 0, (8 << 20) + 1)));
        fails(Kind.PAYLOAD_TOO_LARGE, () -> readOne(Type.AUDIO_PACKET, header(Type.AUDIO_PACKET.value, 0, (64 << 10) + 1)));
        fails(Kind.PAYLOAD_TOO_LARGE, () -> readOne(Type.PING, header(Type.PING.value, 0, -1)));
        fails(Kind.PAYLOAD_TOO_LARGE, () -> readOne(Type.PING, header(UNKNOWN, OPTIONAL, (1 << 20) + 1)));
    }

    private static void writeLimits() throws IOException {
        check(new LinkMessages.ScrcpyControl(new byte[(1 << 20) - 4]).frame().length == (1 << 20) + 8, "size");
        fails(Kind.PAYLOAD_TOO_LARGE, () -> new LinkMessages.ScrcpyControl(new byte[(1 << 20) - 3]).frame());
        // Failure: 1 byte of code, 2 bytes of length, then the text.
        new LinkMessages.Failure(LinkMessages.ErrorCode.DISPLAY_FAILED, "x".repeat(4093)).frame();
        fails(Kind.PAYLOAD_TOO_LARGE,
            () -> new LinkMessages.Failure(LinkMessages.ErrorCode.DISPLAY_FAILED, "x".repeat(4094)).frame());
        // OpenSession is on control, so only the u16 length limits this string.
        openSession(0xffff, "x".repeat(65535)).frame();
        fails(Kind.OUT_OF_RANGE, () -> openSession(0xffff, "x".repeat(65536)).frame());
        fails(Kind.OUT_OF_RANGE, () -> openSession(0x10000, "").frame());
        fails(Kind.OUT_OF_RANGE, () -> openSession(-1, "").frame());
        new LinkMessages.SetBitRate(0xffffffffL).frame();
        fails(Kind.OUT_OF_RANGE, () -> new LinkMessages.SetBitRate(0x100000000L).frame());
    }

    private static void payloadLengths() throws IOException {
        for (Type type : Type.values()) {
            byte[] payload = payload(type);
            for (int size = 0; size < payload.length; size++) {
                byte[] part = frame(type.value, 0, Arrays.copyOf(payload, size));
                fails(Kind.PAYLOAD_TOO_SHORT, () -> readOne(type, part));
            }
            equal(readOne(type, padded(type, payload.length + 7)), readOne(type));
        }
        // The field claims 4 GiB. The reader has to compare that with what is left.
        fails(Kind.PAYLOAD_TOO_SHORT,
            () -> readOne(Type.SCRCPY_CONTROL, frame(Type.SCRCPY_CONTROL.value, 0, unhex("ffffffff00"))));
    }

    private static void badValues() throws IOException {
        fails(Kind.BAD_BOOL, () -> readOne(Type.SET_VIDEO_PAUSED, frame(Type.SET_VIDEO_PAUSED.value, 0, new byte[] {2})));
        fails(Kind.UNKNOWN_VALUE, () -> readOne(Type.FAILURE, frame(Type.FAILURE.value, 0, unhex("c80000"))));
        // A byte that never occurs, "/" in two bytes, half of a surrogate pair, a cut-off character.
        for (String text : new String[] {"ff", "c0af", "eda080", "f09f93"}) {
            byte[] payload = unhex("01" + String.format("%04x", text.length() / 2) + text);
            fails(Kind.INVALID_UTF8, () -> readOne(Type.FAILURE, frame(Type.FAILURE.value, 0, payload)));
        }
    }

    private static void unknownTypes() throws IOException {
        fails(Kind.UNKNOWN_TYPE, () -> readOne(Type.PING, frame(UNKNOWN, 0, new byte[3])));
        // Only bit 0 means optional.
        fails(Kind.UNKNOWN_TYPE, () -> readOne(Type.PING, frame(UNKNOWN, 0xfffe, new byte[3])));
        byte[] skipped = join(frame(UNKNOWN, OPTIONAL, new byte[20000]), frame(UNKNOWN, OPTIONAL, new byte[0]));
        equal(readOne(Type.PING, join(skipped, golden.get(Type.PING))), readOne(Type.PING));
    }

    /** Flag bit 0 is all that a reader without the type goes by. */
    private static void newerMessages() throws IOException {
        for (Type type : Type.values()) {
            int flags = ByteBuffer.wrap(golden.get(type)).getShort(2);
            check(flags == (type.since > 0 ? OPTIONAL : 0), type + " has the flags " + flags);
        }
        check(Type.OPEN_HOME.since == 1 && Type.HOME_RESULT.since == 1 && Type.LINK_REPORT.since == 0, "since");
    }

    private static void wrongPlace() {
        byte[] ping = golden.get(Type.PING);
        fails(Kind.WRONG_SIDE, () -> read(ping, Side.PHONE, Channel.CONTROL));
        fails(Kind.WRONG_CHANNEL, () -> read(ping, Side.MAC, Channel.VIDEO));
        fails(Kind.WRONG_CHANNEL, () -> read(ping, Side.MAC, null));
        // The optional flag does not excuse a known type.
        fails(Kind.WRONG_CHANNEL, () -> read(frame(Type.PING.value, OPTIONAL, payload(Type.PING)), Side.MAC, Channel.VIDEO));
        for (Channel channel : Channel.values()) {
            passes(() -> read(golden.get(Type.FAILURE), Side.PHONE, channel));
        }
    }

    private static void openBetweenMessages() throws IOException {
        byte[] video = padded(Type.VIDEO_FRAME, 5000);
        InputStream in = new ByteArrayInputStream(join(golden.get(Type.WELCOME), video));
        FrameReader reader = new FrameReader(in, Side.PHONE);
        equal(reader.next(), readOne(Type.WELCOME));
        reader.open(Channel.VIDEO);
        equal(reader.next(), readOne(Type.VIDEO_FRAME));
    }

    /** Damaged frames give a message or a LinkException, and nothing else. */
    private static void fuzz() throws IOException {
        Random random = new Random(20261224);
        Type[] types = Type.values();
        int messages = 0;
        int errors = 0;
        for (int round = 0; round < 200_000; round++) {
            Type type = types[random.nextInt(types.length)];
            byte[] bytes = join(golden.get(type), golden.get(type));
            for (int change = random.nextInt(4); change > 0; change--) {
                bytes[random.nextInt(bytes.length)] = (byte) random.nextInt();
            }
            FrameReader reader = reader(new ByteArrayInputStream(bytes), type);
            try {
                for (LinkMessage message = reader.next(); message != null; message = reader.next()) {
                    message.frame();
                    messages++;
                }
            } catch (LinkException e) {
                errors++;
            }
        }
        check(messages > 1000 && errors > 1000, "expected both results: " + messages + ", " + errors);
    }

    // Helpers

    private static LinkMessages.OpenSession openSession(int width, String app) {
        return new LinkMessages.OpenSession(ID, width, 1, 1, 60, false, LinkMessages.VideoCodec.H264, 1,
            LinkMessages.AudioCodec.NONE, app);
    }

    /** A reader in the state in which this type is allowed. */
    private static FrameReader reader(InputStream in, Type type) {
        FrameReader reader = new FrameReader(in, type.sender);
        if (type.channel != null) reader.open(type.channel);
        return reader;
    }

    private static LinkMessage readOne(Type type) throws IOException {
        return readOne(type, golden.get(type));
    }

    private static LinkMessage readOne(Type type, byte[] frame) throws IOException {
        return reader(new ByteArrayInputStream(frame), type).next();
    }

    private static LinkMessage read(byte[] frame, Side sender, Channel channel) throws IOException {
        FrameReader reader = new FrameReader(new ByteArrayInputStream(frame), sender);
        if (channel != null) reader.open(channel);
        return reader.next();
    }

    private static byte[] payload(Type type) {
        byte[] frame = golden.get(type);
        return Arrays.copyOfRange(frame, 8, frame.length);
    }

    private static byte[] padded(Type type, int size) {
        return frame(type.value, 0, Arrays.copyOf(payload(type), size));
    }

    private static byte[] header(int type, int flags, int length) {
        return ByteBuffer.allocate(8).putShort((short) type).putShort((short) flags).putInt(length).array();
    }

    private static byte[] frame(int type, int flags, byte[] payload) {
        return join(header(type, flags, payload.length), payload);
    }

    private static byte[] join(byte[] first, byte[] second) {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        out.write(first, 0, first.length);
        out.write(second, 0, second.length);
        return out.toByteArray();
    }

    private static byte[] unhex(String text) {
        byte[] bytes = new byte[text.length() / 2];
        for (int i = 0; i < bytes.length; i++) {
            bytes[i] = (byte) Integer.parseInt(text.substring(2 * i, 2 * i + 2), 16);
        }
        return bytes;
    }

    private static void test(String name, Test test) {
        try {
            test.run();
            System.out.println("ok    " + name);
        } catch (Exception | AssertionError e) {
            failures++;
            System.out.println("FAIL  " + name);
            e.printStackTrace(System.out);
        }
    }

    private static void fails(Kind kind, Test test) {
        try {
            test.run();
        } catch (LinkException e) {
            check(e.kind == kind, "expected " + kind + ", got " + e.kind + ": " + e.getMessage());
            return;
        } catch (Exception e) {
            throw new AssertionError("expected " + kind + ", got " + e, e);
        }
        throw new AssertionError("expected " + kind + ", but it passed");
    }

    private static void passes(Test test) {
        try {
            test.run();
        } catch (Exception e) {
            throw new AssertionError("expected no error, got " + e, e);
        }
    }

    private static void equal(Object actual, Object expected) {
        check(actual.equals(expected), "expected " + expected + ", got " + actual);
    }

    private static void check(boolean condition, String text) {
        if (!condition) throw new AssertionError(text);
    }
}
