package dev.mirror.helper;

import android.net.LocalSocket;
import android.net.LocalSocketAddress;
import dev.mirror.link.LinkMessages.AudioCodec;
import java.io.BufferedReader;
import java.io.File;
import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.SecureRandom;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.atomic.AtomicBoolean;

/**
 * One scrcpy-server process and its sockets.
 *
 * The server listens on the abstract socket scrcpy_SCID and accepts video, sound and control in
 * this order. It ends when its control socket closes.
 */
final class ScrcpyChild implements Child {
    /** "MR" in the upper half marks our sessions. scrcpy's own ids are random. */
    private static final int MARK = 0x4d520000;
    private static final long CONNECT_MS = 8_000;
    private static final long RETRY_MS = 5;
    private static final long EXIT_MS = 2_000;
    private static final int CONTROL_LIMIT_BYTES = 1024 * 1024;

    private final HelperFiles files;
    private final Timers timers;
    private final SessionRequest request;
    private final ChildListener listener;
    private final Runnable onExit;
    private final String scid = String.format("%08x", MARK | new SecureRandom().nextInt(0x10000));
    private final MessageQueue control = new MessageQueue(CONTROL_LIMIT_BYTES);
    private final List<LocalSocket> sockets = new ArrayList<>();
    private final AtomicBoolean ended = new AtomicBoolean();
    private Process process;
    private boolean connected;
    private boolean stopped;
    private volatile String lastLine = "";

    /** onExit runs once, when no process is left. */
    ScrcpyChild(HelperFiles files, Timers timers, SessionRequest request, ChildListener listener, Runnable onExit) {
        this.files = files;
        this.timers = timers;
        this.request = request;
        this.listener = listener;
        this.onExit = onExit;
    }

    void start() {
        if (!request.startApp.isEmpty()) send(ControlMessages.startApp(request.startApp));
        Threads.start("child-video", this::run);
    }

    @Override
    public void send(byte[] controlMessage) {
        if (!control.offer(controlMessage)) end("scrcpy-server stopped reading its control socket.");
    }

    @Override
    public void stop() {
        Process running;
        synchronized (this) {
            if (stopped) return;
            stopped = true;
            running = process;
            for (LocalSocket socket : sockets) shutDown(socket);
            // Until it has all its sockets, the server has no display and would wait for them.
            if (running != null && !connected) running.destroyForcibly();
        }
        control.close();
        // The server closes its display and exits by itself. This is for one that hangs.
        if (running != null) timers.after(EXIT_MS, running::destroyForcibly);
    }

    /** For a helper that cannot wait any longer. */
    synchronized void kill() {
        if (process != null) process.destroyForcibly();
    }

    /** Starts the process, then reads the video until the end. */
    private void run() {
        Path copy = null;
        boolean launched = false;
        try {
            copy = files.copyServer(scid);
            Process started = launch(copy);
            launched = true;
            Threads.start("child-log", () -> readLog(started));
            connect(started, copy);
        } catch (IOException e) {
            end(e.getMessage() + (lastLine.isEmpty() ? "" : " Its last line: " + lastLine));
        } catch (InterruptedException e) {
            end("The helper stops.");
        } finally {
            delete(copy);
            end("scrcpy-server closed the video. Its last line: " + lastLine);
            if (!launched) onExit.run();
        }
    }

    private Process launch(Path server) throws IOException {
        ProcessBuilder builder = new ProcessBuilder(ScrcpyArguments.command(request, scid));
        builder.environment().put("CLASSPATH", server.toString());
        builder.directory(new File("/"));
        builder.redirectErrorStream(true);
        synchronized (this) {
            if (stopped) throw new IOException("The session ended before its display opened.");
            process = builder.start();
            return process;
        }
    }

    private void connect(Process started, Path copy) throws IOException, InterruptedException {
        InputStream video = connectFirst(started).getInputStream();
        if (video.read() != 0) throw new IOException("scrcpy-server closed its socket at the start.");
        // The server runs from its open file by now.
        delete(copy);
        if (request.audioCodec != AudioCodec.NONE) {
            InputStream sound = open().getInputStream();
            Threads.start("child-sound", () -> read(() -> ScrcpyAudioReader.read(sound, request.audioCodec, listener)));
        }
        LocalSocket commands = open();
        InputStream answers = commands.getInputStream();
        Threads.start("child-device", () -> read(() -> ScrcpyDeviceReader.read(answers, listener)));
        Threads.start("child-control", new QueueWriter(control, commands.getOutputStream(), () -> {}));
        synchronized (this) {
            connected = true;
        }
        ScrcpyVideoReader.read(video, request.videoCodec, listener);
    }

    /** The server takes a few hundred milliseconds to listen, and nothing tells when it does. */
    private LocalSocket connectFirst(Process started) throws IOException, InterruptedException {
        long limit = timers.nowMs() + CONNECT_MS;
        while (true) {
            try {
                return open();
            } catch (IOException e) {
                if (!started.isAlive()) throw new IOException("scrcpy-server ended at the start.");
                if (timers.nowMs() > limit) throw new IOException("scrcpy-server did not listen within " + CONNECT_MS + " ms.");
                Thread.sleep(RETRY_MS);
            }
        }
    }

    private LocalSocket open() throws IOException {
        LocalSocket socket = new LocalSocket();
        try {
            socket.connect(new LocalSocketAddress("scrcpy_" + scid));
            // Any program may take a name in Android's abstract namespace.
            int owner = socket.getPeerCredentials().getUid();
            if (owner != android.os.Process.myUid()) {
                throw new IOException("Socket scrcpy_" + scid + " belongs to user " + owner + ". Expected our own.");
            }
            synchronized (this) {
                if (stopped) throw new IOException("The session ended before its display opened.");
                sockets.add(socket);
            }
            return socket;
        } catch (IOException e) {
            socket.close();
            throw e;
        }
    }

    private interface Reading {
        void run() throws IOException;
    }

    private void read(Reading reading) {
        try {
            reading.run();
        } catch (IOException e) {
            end(e.getMessage());
        }
    }

    /** Runs until the process has ended. Its output must be read, or the server would block on it. */
    private void readLog(Process started) {
        try (BufferedReader lines = new BufferedReader(
                new InputStreamReader(started.getInputStream(), StandardCharsets.UTF_8))) {
            for (String line = lines.readLine(); line != null; line = lines.readLine()) {
                int displayId = ScrcpyArguments.displayId(line);
                if (displayId >= 0) listener.displayOpened(displayId);
                if (line.contains("ERROR") || line.contains("WARN")) Trace.log("scrcpy " + scid + ": " + line);
                lastLine = line;
            }
            started.waitFor();
        } catch (IOException e) {
            Trace.log("Could not read the log of scrcpy-server", e);
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }
        end("scrcpy-server exited. Its last line: " + lastLine);
        closeSockets();
        onExit.run();
    }

    private void end(String why) {
        if (!ended.compareAndSet(false, true)) return;
        stop();
        listener.ended(why);
    }

    private synchronized void closeSockets() {
        for (LocalSocket socket : sockets) {
            try {
                socket.close();
            } catch (IOException e) {
                // Nothing is left to do.
            }
        }
        sockets.clear();
    }

    /** Wakes the threads that read or write the socket. Closing it alone would not. */
    private static void shutDown(LocalSocket socket) {
        try {
            socket.shutdownInput();
            socket.shutdownOutput();
        } catch (IOException e) {
            // The server closed it first.
        }
    }

    private static void delete(Path copy) {
        if (copy == null) return;
        try {
            Files.deleteIfExists(copy);
        } catch (IOException e) {
            Trace.log("Could not delete a copy of scrcpy-server", e);
        }
    }
}
