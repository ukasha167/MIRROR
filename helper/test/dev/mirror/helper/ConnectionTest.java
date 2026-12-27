package dev.mirror.helper;

import dev.mirror.link.LinkMessages.AudioConfig;
import dev.mirror.link.LinkMessages.AudioPacket;
import dev.mirror.link.LinkMessages.Channel;
import dev.mirror.link.LinkMessages.CloseSession;
import dev.mirror.link.LinkMessages.EndReason;
import dev.mirror.link.LinkMessages.ErrorCode;
import dev.mirror.link.LinkMessages.Failure;
import dev.mirror.link.LinkMessages.Hello;
import dev.mirror.link.LinkMessages.HomeOutcome;
import dev.mirror.link.LinkMessages.HomeResult;
import dev.mirror.link.LinkMessages.OpenHome;
import dev.mirror.link.LinkMessages.PhoneScreen;
import dev.mirror.link.LinkMessages.Ping;
import dev.mirror.link.LinkMessages.Pong;
import dev.mirror.link.LinkMessages.RequestKeyFrame;
import dev.mirror.link.LinkMessages.ScrcpyControl;
import dev.mirror.link.LinkMessages.SessionEnded;
import dev.mirror.link.LinkMessages.SessionOpened;
import dev.mirror.link.LinkMessages.SetBitRate;
import dev.mirror.link.LinkMessages.SetVideoPaused;
import dev.mirror.link.LinkMessages.VideoConfig;
import dev.mirror.link.LinkMessages.VideoFrame;
import java.io.IOException;
import java.net.ServerSocket;
import java.net.Socket;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.KeyPair;
import java.security.cert.X509Certificate;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import java.util.function.Supplier;
import java.util.stream.Stream;

/** The whole helper over real TLS connections on this computer, with fake children. */
public final class ConnectionTest {
    final FakeChild.Starter starter = new FakeChild.Starter();
    final FakeHome home = new FakeHome();
    final FakeCork.Maker corks = new FakeCork.Maker();
    Supplier<PhoneScreen> screen = () -> null;
    private final KeyPair key = Samples.key();
    private final X509Certificate certificate = Samples.certificate(key);
    /** Files arrive here. */
    Path goal;
    final List<Path> shown = java.util.Collections.synchronizedList(new ArrayList<>());
    private Transfers transfers;
    private Helper helper;
    private Identity identity;
    TestMac mac;

    private ConnectionTest() throws Exception {}

    interface Body {
        void run(ConnectionTest test) throws Exception;
    }

    static void withHelper(Body body) throws Exception {
        Path root = Files.createTempDirectory("mirror-helper-test");
        ConnectionTest test = new ConnectionTest();
        try {
            HelperFiles files = new HelperFiles(root);
            test.goal = Files.createDirectory(root.resolve("Download"));
            test.transfers = new Transfers(test.goal, root.resolve("shared"), test.shown::add);
            Files.write(files.macCertificate, test.certificate.getEncoded());
            test.identity = Identity.load(files);
            test.helper = new Helper(test.identity, new SystemTimers(), test.starter, Samples.phone(test.home), test.corks, test.transfers, () -> test.screen.get(), 0, "1.0-test", "Test phone");
            test.helper.start();
            test.mac = new TestMac(test.key, test.certificate, test.identity.phone, "127.0.0.1", test.helper.port());
            body.run(test);
        } finally {
            if (test.helper != null) test.helper.stop();
            try (Stream<Path> all = Files.walk(root)) {
                all.sorted(java.util.Comparator.reverseOrder()).forEach(path -> path.toFile().delete());
            }
        }
    }

    static void until(String what, java.util.function.BooleanSupplier done) throws Exception {
        for (int i = 0; i < 300 && !done.getAsBoolean(); i++) Thread.sleep(10);
        Check.isTrue(done.getAsBoolean(), what);
    }

    public static void aSessionFromStartToEnd() throws Exception {
        withHelper(test -> {
            TestMac.Link control = test.mac.control();
            control.send(new Ping(7, 99));
            Pong pong = control.next(Pong.class);
            Check.isTrue(pong.sequence == 7 && pong.macTimeUs == 99, "Pong");

            control.send(Samples.open(Samples.ID));
            until("a child starts", () -> !test.starter.children.isEmpty());
            FakeChild child = test.starter.last();
            child.open(57);
            Check.equal(57L, control.next(SessionOpened.class).displayId);

            TestMac.Link video = test.mac.open(Channel.VIDEO, Samples.ID);
            VideoConfig config = video.next(VideoConfig.class);
            Check.isTrue(config.width == 1080 && config.height == 2340, "size");
            Check.isTrue(video.next(VideoFrame.class).keyFrame, "a key frame first");
            byte[] large = new byte[3_000_000];
            large[2_999_999] = 5;
            child.events.videoFrame(20, false, large);
            Check.equal(large, video.next(VideoFrame.class).data);

            child.events.audioConfig(dev.mirror.link.LinkMessages.AudioCodec.PCM, new byte[0]);
            TestMac.Link audio = test.mac.open(Channel.AUDIO, Samples.ID);
            Check.equal(48000L, audio.next(AudioConfig.class).sampleRate);
            child.events.audioPacket(30, new byte[4096]);
            Check.equal(4096, audio.next(AudioPacket.class).data.length);

            control.send(new ScrcpyControl(new byte[] {4, 0}));
            control.send(new RequestKeyFrame());
            until("both reach the child", () -> child.count(4) == 1 && child.keyFrameRequests() == 1);
            control.send(new SetBitRate(1_000));
            control.send(new SetVideoPaused(true));
            until("the lowest bit rate, then a pause", () -> child.bitRate() == 2_000_000 && child.pauses().equals("1"));

            control.send(new CloseSession(Samples.ID));
            Check.equal(EndReason.CLOSED_BY_MAC, control.next(SessionEnded.class).reason);
            until("the child stops", () -> child.stopped);
            Check.isTrue(video.ends() && audio.ends(), "video and sound close");

            // The control connection goes on, and closing twice does no harm.
            control.send(new CloseSession(Samples.ID));
            control.next(SessionEnded.class);
            control.send(new ScrcpyControl(new byte[] {4, 0}));
            control.send(new Ping(8, 1));
            Check.equal(8L, control.next(Pong.class).sequence);
        });
    }

    public static void homeOpensOnTheSessionsDisplayAndIsAnswered() throws Exception {
        withHelper(test -> {
            TestMac.Link control = test.mac.control();
            control.send(Samples.open(Samples.ID));
            until("a child starts", () -> !test.starter.children.isEmpty());
            test.starter.last().open(57);
            control.next(SessionOpened.class);
            control.send(new OpenHome());
            until("Home starts", () -> test.home.displays().equals(List.of(57)));
            // The start takes its time. The connection goes on.
            control.send(new Ping(9, 1));
            Check.equal(9L, control.next(Pong.class).sequence);
            test.home.answer(new HomeResult(HomeOutcome.NOT_INSTALLED, "none"));
            Check.equal(HomeOutcome.NOT_INSTALLED, control.next(HomeResult.class).outcome);
        });
    }

    public static void aDroppedConnectionResumes() throws Exception {
        withHelper(test -> {
            TestMac.Link control = test.mac.control();
            control.send(Samples.open(Samples.ID));
            until("a child starts", () -> !test.starter.children.isEmpty());
            test.starter.last().open(57);
            control.next(SessionOpened.class);
            TestMac.Link video = test.mac.open(Channel.VIDEO, Samples.ID);
            video.next(VideoFrame.class);
            control.socket.close();
            video.socket.close();

            TestMac.Link second = test.mac.control();
            second.send(Samples.open(Samples.ID));
            Check.isTrue(second.next(SessionOpened.class).resumed, "resumed");
            TestMac.Link again = test.mac.open(Channel.VIDEO, Samples.ID);
            again.next(VideoConfig.class);
            until("the child is asked", () -> test.starter.last().keyFrameRequests() == 1);
            test.starter.last().events.videoFrame(5, true, new byte[] {5});
            Check.equal(5L, again.next(VideoFrame.class).timeUs);
            Check.equal(1, test.starter.children.size());
        });
    }

    public static void onlyThePairedMacGetsIn() throws Exception {
        withHelper(test -> {
            KeyPair other = Samples.key();
            X509Certificate wrong = Samples.certificate(other);
            TestMac stranger = new TestMac(other, wrong, test.identity.phone, "127.0.0.1", test.helper.port());
            Check.isTrue(refused(stranger), "another certificate");
            // The right certificate without its key.
            TestMac thief = new TestMac(other, test.certificate, test.identity.phone, "127.0.0.1", test.helper.port());
            Check.isTrue(refused(thief), "a copied certificate");
            // And the Mac refuses another phone.
            TestMac careful = new TestMac(test.key, test.certificate, wrong, "127.0.0.1", test.helper.port());
            Check.isTrue(refused(careful), "another phone");
            test.mac.control().close();
        });
    }

    /** In TLS 1.3 the client learns of a refusal at its first read. */
    private static boolean refused(TestMac mac) {
        try {
            mac.control();
            return false;
        } catch (IOException e) {
            return true;
        }
    }

    public static void aBadHelloGetsAFailure() throws Exception {
        withHelper(test -> {
            Check.equal(ErrorCode.UNSUPPORTED_VERSION, answer(test, new Hello(2, 0, Channel.CONTROL, TestMac.NONE, "t").frame()));
            Check.equal(ErrorCode.UNKNOWN_SESSION, answer(test, new Hello(1, 0, Channel.VIDEO, Samples.ID, "t").frame()));
            Check.equal(ErrorCode.MALFORMED_MESSAGE, answer(test, new Hello(1, 0, Channel.CONTROL, Samples.ID, "t").frame()));
            Check.equal(ErrorCode.UNEXPECTED_MESSAGE, answer(test, new Ping(1, 1).frame()));
            Check.equal(ErrorCode.MESSAGE_TOO_LARGE, answer(test, new byte[] {0, 1, 0, 0, 0x7f, 0, 0, 0}));
        });
    }

    private static ErrorCode answer(ConnectionTest test, byte[] first) throws IOException {
        try (TestMac.Link link = test.mac.secure()) {
            link.sendRaw(first);
            ErrorCode code = link.next(Failure.class).code;
            Check.isTrue(link.ends(), "closed after Failure");
            return code;
        }
    }

    public static void aBrokenRuleAfterWelcomeGetsAFailure() throws Exception {
        withHelper(test -> {
            Check.equal(ErrorCode.UNEXPECTED_MESSAGE, afterWelcome(test, new Hello(1, 0, Channel.CONTROL, TestMac.NONE, "t").frame()));
            Check.equal(ErrorCode.UNEXPECTED_MESSAGE, afterWelcome(test, new RequestKeyFrame().frame()));
            Check.equal(ErrorCode.MALFORMED_MESSAGE, afterWelcome(test, Samples.open(Samples.ID, 1, 1, "").frame()));
            Check.equal(ErrorCode.MALFORMED_MESSAGE, afterWelcome(test, Samples.open(Samples.ID, 800, 800, "no app").frame()));
            Check.equal(ErrorCode.MESSAGE_TOO_LARGE, afterWelcome(test, new byte[] {0, 23, 0, 0, 0x7f, 0, 0, 0}));
            Check.equal(0, test.starter.children.size());

            // The same on a video connection, and with a second session on one control connection.
            TestMac.Link control = test.mac.control();
            control.send(Samples.open(Samples.ID));
            until("a child starts", () -> !test.starter.children.isEmpty());
            TestMac.Link video = test.mac.open(Channel.VIDEO, Samples.ID);
            video.sendRaw(new Hello(1, 0, Channel.VIDEO, Samples.ID, "t").frame());
            Check.equal(ErrorCode.UNEXPECTED_MESSAGE, video.next(Failure.class).code);
            Check.isTrue(video.ends(), "closed after Failure");
            control.send(Samples.open(new UUID(3, 3)));
            Check.equal(ErrorCode.UNEXPECTED_MESSAGE, control.next(Failure.class).code);
        });
    }

    private static ErrorCode afterWelcome(ConnectionTest test, byte[] message) throws IOException {
        try (TestMac.Link link = test.mac.control()) {
            link.sendRaw(message);
            ErrorCode code = link.next(Failure.class).code;
            Check.isTrue(link.ends(), "closed after Failure");
            return code;
        }
    }

    public static void strangersThatSayNothingAreClosed() throws Exception {
        withHelper(test -> {
            long start = System.nanoTime();
            List<Socket> silent = new ArrayList<>();
            for (int i = 1; i < HandshakeGate.LIMIT_PER_ADDRESS; i++) silent.add(test.mac.raw());
            // After TLS, waiting with Hello counts as well.
            TestMac.Link noHello = test.mac.secure();
            for (Socket socket : silent) Check.isTrue(closed(socket), "closed");
            Check.isTrue(noHello.ends(), "closed without Hello");
            long seconds = (System.nanoTime() - start) / 1_000_000_000;
            Check.isTrue(seconds >= 4 && seconds < 8, "after 5 s, not " + seconds);
            test.mac.control().close();
        });
    }

    public static void silentStrangersMakeRoomForTheMac() throws Exception {
        withHelper(test -> {
            long start = System.nanoTime();
            List<Socket> silent = new ArrayList<>();
            for (int i = 0; i < 60; i++) {
                silent.add(test.mac.raw());
                if (i >= HandshakeGate.LIMIT_PER_ADDRESS) Check.isTrue(closed(silent.get(i - HandshakeGate.LIMIT_PER_ADDRESS)), "the oldest closed");
                // The gate turns newcomers away while too many ended ones have not left yet. RuleTest checks that.
                until("the ended ones leave", () -> test.helper.gate.leaving() < HandshakeGate.LIMIT - 1);
            }
            test.mac.control().close();
            long threads = Thread.getAllStackTraces().keySet().stream().filter(each -> each.getName().equals("link-read")).count();
            Check.isTrue(threads <= 2 * HandshakeGate.LIMIT, threads + " threads");
            long ms = (System.nanoTime() - start) / 1_000_000;
            Check.isTrue(ms < 4_000, "before the 5 s are over, not after " + ms + " ms");
            for (Socket socket : silent) socket.close();
        });
    }

    private static boolean closed(Socket socket) {
        try {
            // TLS may send an alert before the end.
            while (socket.getInputStream().read() >= 0) { }
            return true;
        } catch (java.net.SocketTimeoutException e) {
            return false;
        } catch (IOException e) {
            return true;
        }
    }

    public static void idleConnectionsMakeRoom() throws Exception {
        withHelper(test -> {
            List<TestMac.Link> links = new ArrayList<>();
            TestMac.Link busy = test.mac.control();
            busy.send(Samples.open(Samples.ID));
            until("a child starts", () -> !test.starter.children.isEmpty());
            for (int i = 1; i < ConnectionTable.LIMIT; i++) links.add(test.mac.control());
            TestMac.Link late = test.mac.control();
            late.send(new Ping(1, 1));
            late.next(Pong.class);
            Check.isTrue(links.get(0).ends(), "the oldest idle one closed");
            busy.send(new Ping(2, 2));
            busy.next(Pong.class);
        });
    }

    public static void stopTellsEveryMac() throws Exception {
        withHelper(test -> {
            TestMac.Link idle = test.mac.control();
            TestMac.Link busy = test.mac.control();
            busy.send(Samples.open(Samples.ID));
            until("a child starts", () -> !test.starter.children.isEmpty());
            test.starter.last().open(57);
            busy.next(SessionOpened.class);
            Thread stop = new Thread(() -> {
                try {
                    test.helper.stop();
                } catch (InterruptedException e) {
                    throw new IllegalStateException(e);
                }
            });
            stop.start();
            Check.equal(EndReason.HELPER_STOPPING, busy.next(SessionEnded.class).reason);
            Check.equal(ErrorCode.HELPER_STOPPING, busy.next(Failure.class).code);
            Check.equal(ErrorCode.HELPER_STOPPING, idle.next(Failure.class).code);
            idle.close();
            busy.close();
            stop.join(5_000);
            Check.isTrue(!stop.isAlive() && test.starter.last().stopped, "stopped");
            Check.isTrue(refused(test.mac), "the port is closed");
        });
    }

    public static void aTakenPortIsReplaced() throws Exception {
        try (ServerSocket other = new ServerSocket(0)) {
            withHelper(test -> {
                Helper second = new Helper(test.identity, new SystemTimers(), test.starter, Samples.phone(test.home), test.corks, test.transfers, () -> test.screen.get(), other.getLocalPort(), "b", "m");
                Check.isTrue(second.port() != other.getLocalPort() && second.port() > 0, "another port");
                second.stop();
            });
        }
    }
}
