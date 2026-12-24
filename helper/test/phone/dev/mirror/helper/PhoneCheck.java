package dev.mirror.helper;

import dev.mirror.link.LinkMessages.AudioCodec;
import dev.mirror.link.LinkMessages.EndReason;
import java.io.IOException;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.security.KeyFactory;
import java.security.KeyPair;
import java.security.cert.X509Certificate;
import java.security.spec.PKCS8EncodedKeySpec;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Base64;
import java.util.List;
import java.util.UUID;

/** Checks a real phone. helper/test/phone/check.sh runs it. */
public final class PhoneCheck {
    private final TestMac mac;
    private final Path work;

    private PhoneCheck(Path work, String host, int port, String phoneCertificate) throws Exception {
        this.work = work;
        X509Certificate own = SelfSigned.parse(Files.readAllBytes(work.resolve("mac.crt")));
        KeyPair key = new KeyPair(own.getPublicKey(), KeyFactory.getInstance("EC")
            .generatePrivate(new PKCS8EncodedKeySpec(Files.readAllBytes(work.resolve("mac.key")))));
        mac = new TestMac(key, own, SelfSigned.parse(Base64.getDecoder().decode(phoneCertificate)), host, port);
    }

    /** Arguments: closed APP..., end, make-key DIR, or check|media|time|hold DIR HOST PORT CERTIFICATE. */
    public static void main(String[] args) throws Exception {
        if (args[0].equals("closed")) {
            try {
                for (int i = 1; i < args.length; i++) OwnApps.requireClosed(args[i]);
            } catch (IOException | IllegalArgumentException e) {
                System.err.println("FAILED: " + e.getMessage());
                System.exit(1);
            }
            return;
        }
        if (args[0].equals("end")) {
            OwnApps.endAll();
            return;
        }
        Path work = Paths.get(args[1]);
        if (args[0].equals("make-key")) {
            KeyPair key = Samples.key();
            Files.write(work.resolve("mac.key"), key.getPrivate().getEncoded());
            Files.write(work.resolve("mac.crt"), Samples.certificate(key).getEncoded());
            return;
        }
        PhoneCheck check = new PhoneCheck(work, args[2], Integer.parseInt(args[3]), args[4]);
        switch (args[0]) {
            case "check": check.sessions(); break;
            case "media": new PhoneMedia(check.mac, work).run(); break;
            case "time": check.time(10); break;
            case "hold": check.hold(); break;
            default: throw new IllegalArgumentException(args[0]);
        }
        System.exit(0);
    }

    static String shell(String command) throws Exception {
        Process adb = new ProcessBuilder("adb", "-s", System.getenv("SERIAL"), "shell", command).start();
        String out = new String(adb.getInputStream().readAllBytes(), StandardCharsets.UTF_8);
        adb.waitFor();
        return out;
    }

    /** scrcpy-server processes with the options that only the helper uses together. */
    private static long children() throws Exception {
        return shell("ps -A -o ARGS").lines()
            .filter(line -> line.startsWith("app_process") && line.contains("cleanup=false") && line.matches(".*client_timeout=10( .*)?"))
            .count();
    }

    private static boolean displayExists(long id) throws Exception {
        return Arrays.asList(shell("dumpsys display | grep -oE 'mDisplayId=[0-9]+'").split("\\s+")).contains("mDisplayId=" + id);
    }

    static void ok(String what) {
        System.out.println("ok: " + what);
    }

    static void until(String what, long ms, java.util.concurrent.Callable<Boolean> done) throws Exception {
        long end = System.nanoTime() + ms * 1_000_000;
        while (!done.call()) {
            if (System.nanoTime() > end) throw new IOException("not within " + ms + " ms: " + what);
            Thread.sleep(50);
        }
    }

    /** Decodes the recording and compares the picture after this many frames with the last one. */
    private long changedPixels(PhoneSession session, int before) throws Exception {
        Path file = work.resolve("video.h265");
        Files.write(file, session.recording());
        Process ffmpeg = new ProcessBuilder("ffmpeg", "-v", "error", "-i", file.toString(), "-fps_mode", "passthrough",
            "-f", "rawvideo", "-pix_fmt", "gray", "-").redirectError(ProcessBuilder.Redirect.INHERIT).start();
        int size = session.config.width * session.config.height;
        byte[] old = null;
        byte[] last = null;
        int count = 0;
        for (byte[] next = ffmpeg.getInputStream().readNBytes(size); next.length == size;
                next = ffmpeg.getInputStream().readNBytes(size)) {
            if (count++ == before) old = next;
            last = next;
        }
        Files.delete(file);
        Check.isTrue(old != null && count > before + 1, "ffmpeg decoded " + count + " pictures");
        long changed = 0;
        for (int i = 0; i < size; i++) if (Math.abs((old[i] & 0xff) - (last[i] & 0xff)) > 32) changed++;
        return changed;
    }

    /** Connections that say nothing for 5 s hold every place of their address. */
    private void strangers() throws Exception {
        List<Socket> silent = new ArrayList<>();
        for (int i = 0; i < 40; i++) silent.add(mac.raw());
        Thread.sleep(500);
        // adbd opened them. It must not count as an app, or the Mac could not get in either.
        String users = shell("cat /proc/net/tcp /proc/net/tcp6 | awk '$4 == \"01\" && $3 ~ /:B809$/ { print $8 }' | sort -u").trim();
        Check.equal("2000", users);
        long start = System.nanoTime();
        mac.control().close();
        long ms = (System.nanoTime() - start) / 1_000_000;
        Check.isTrue(ms < 2_000, "the Mac gets in after " + ms + " ms");
        for (Socket socket : silent) socket.close();
        ok("the Mac gets in after " + ms + " ms while 40 connections say nothing");
    }

    private void sessions() throws Exception {
        strangers();
        UUID id = UUID.randomUUID();
        PhoneSession first = new PhoneSession(mac, id, AudioCodec.PCM);
        ok(String.format("opened in %.0f ms, key frame of %d bytes after %.0f ms, %d x %d", first.openedMs,
            first.firstFrame.data.length, first.firstFrameMs, first.config.width, first.config.height));

        // Time for the app to open.
        Thread.sleep(3_000);
        // AC, then 5 four times.
        first.touches.tap(12, 55);
        Thread.sleep(700);
        int still = first.frames;
        for (int i = 0; i < 4; i++) {
            first.touches.tap(37, 74);
            Thread.sleep(300);
        }
        Thread.sleep(700);
        long changed = changedPixels(first, still);
        // The cursor that blinks in Calculator is far smaller.
        Check.isTrue(changed > 2_000, "4 taps changed " + changed + " pixels");
        ok("ffmpeg decodes all " + (first.frames + 1) + " frames, and 4 taps changed " + changed + " pixels");
        Check.isTrue(first.soundPackets > 0, "sound arrives");
        Check.isTrue(first.report != null && first.report.bitRate == 8_000_000, "LinkReport arrives");
        ok("sound (" + first.soundPackets + " packets) and LinkReport arrive");

        first.drop();
        Thread.sleep(15_000);
        PhoneSession back = new PhoneSession(mac, id, AudioCodec.NONE);
        Check.isTrue(back.opened.resumed && back.opened.displayId == first.opened.displayId, "the same display");
        ok(String.format("resumed after 15 s with the same display, key frame after %.0f ms", back.firstFrameMs));

        List<PhoneSession> three = new ArrayList<>();
        three.add(back);
        three.add(new PhoneSession(mac, UUID.randomUUID(), AudioCodec.NONE));
        three.add(new PhoneSession(mac, UUID.randomUUID(), AudioCodec.NONE));
        for (PhoneSession session : three) {
            session.refresh();
        }
        Check.equal(3L, children());
        ok("3 sessions at once, each sends a key frame when asked");

        long display = back.opened.displayId;
        back.closeSession();
        until("SessionEnded", 2_000, () -> back.ended != null && back.ended.reason == EndReason.CLOSED_BY_MAC);
        until("the display and process are gone", 4_000, () -> children() == 2 && !displayExists(display));
        ok("CloseSession removed its display and process, the others run on");

        PhoneSession quiet = three.get(1);
        quiet.pinging = false;
        long start = System.nanoTime();
        until("the helper closes the silent connection", 12_000, () -> quiet.controlClosed);
        long closedMs = (System.nanoTime() - start) / 1_000_000;
        Check.isTrue(displayExists(quiet.opened.displayId), "the display is held");
        until("the helper ends the silent session", 65_000, () -> !displayExists(quiet.opened.displayId));
        long endedMs = (System.nanoTime() - start) / 1_000_000;
        Check.isTrue(!three.get(2).controlClosed && children() == 1, "the other session runs on");
        ok("silent session: connections closed after " + closedMs + " ms, display after " + endedMs + " ms");
        ok("one session still runs, for the stop command");
        System.exit(0);
    }

    /** Leaves one session running, for the test that kills the helper. */
    private void hold() throws Exception {
        new PhoneSession(mac, UUID.randomUUID(), AudioCodec.NONE);
        ok("one session runs");
        Thread.sleep(600_000);
    }

    private void time(int runs) throws Exception {
        List<Double> opened = new ArrayList<>();
        List<Double> frames = new ArrayList<>();
        for (int i = 0; i < runs; i++) {
            PhoneSession session = new PhoneSession(mac, UUID.randomUUID(), AudioCodec.NONE);
            opened.add(session.openedMs);
            frames.add(session.firstFrameMs);
            session.closeSession();
            until("SessionEnded", 3_000, () -> session.ended != null);
            session.drop();
            Thread.sleep(1_000);
        }
        print("OpenSession to SessionOpened", opened);
        print("OpenSession to first key frame", frames);
    }

    static void print(String what, List<Double> values) {
        values.sort(null);
        System.out.printf("%s, %d runs: fastest %.0f ms, median %.0f ms, slowest %.0f ms%n", what, values.size(),
            values.get(0), (values.get(values.size() / 2) + values.get((values.size() - 1) / 2)) / 2, values.get(values.size() - 1));
    }
}
