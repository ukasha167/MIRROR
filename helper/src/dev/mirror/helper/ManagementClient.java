package dev.mirror.helper;

import android.net.LocalSocket;
import android.net.LocalSocketAddress;
import android.system.ErrnoException;
import android.system.Os;
import android.system.OsConstants;
import java.io.BufferedReader;
import java.io.Closeable;
import java.io.IOException;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Paths;
import java.util.Arrays;

/**
 * Talks to the helper that runs on this phone, over the abstract socket "mirror-helper".
 *
 * Only one process can hold that name, and the kernel tells its user and process id. So the
 * helper found here is certain, without a pid file that could point to another program.
 */
final class ManagementClient implements Closeable {
    static final String NAME = "mirror-helper";
    static final int STATUS = 's';
    static final int STOP = 'q';
    private static final int ANSWER_MS = 3_000;
    private static final int STOP_MS = 10_000;

    private final LocalSocket socket;
    private final BufferedReader answers;
    private final int pid;

    private ManagementClient(LocalSocket socket) throws IOException {
        this.socket = socket;
        int owner = socket.getPeerCredentials().getUid();
        if (owner != android.os.Process.myUid()) {
            throw new IOException("User " + owner + " holds the socket name " + NAME + ". Expected our own.");
        }
        pid = socket.getPeerCredentials().getPid();
        answers = new BufferedReader(new InputStreamReader(socket.getInputStream(), StandardCharsets.US_ASCII));
    }

    /** Null when no helper runs. */
    static ManagementClient connect() throws IOException {
        LocalSocket socket = new LocalSocket();
        try {
            socket.connect(new LocalSocketAddress(NAME));
        } catch (IOException e) {
            socket.close();
            return null;
        }
        try {
            return new ManagementClient(socket);
        } catch (IOException e) {
            socket.close();
            throw e;
        }
    }

    Status status() throws IOException {
        socket.setSoTimeout(ANSWER_MS);
        socket.getOutputStream().write(STATUS);
        String line = answers.readLine();
        if (line == null) throw new IOException("The running helper closed its socket without an answer.");
        return Status.parse(line);
    }

    /** Returns when the process is gone. Kills it when it does not end by itself. */
    void stop() throws IOException {
        try {
            socket.setSoTimeout(STOP_MS);
            socket.getOutputStream().write(STOP);
            // The kernel closes the socket when the process ends.
            if (answers.readLine() == null) return;
        } catch (IOException e) {
            // It hangs, or it ended before it could read.
        }
        if (!isHelper()) return;
        try {
            Os.kill(pid, OsConstants.SIGKILL);
        } catch (ErrnoException e) {
            throw new IOException("Could not stop the helper, process " + pid + ": " + e.getMessage());
        }
    }

    /** The open socket names the process. Its command line has to agree. */
    private boolean isHelper() {
        try {
            byte[] line = Files.readAllBytes(Paths.get("/proc/" + pid + "/cmdline"));
            return Arrays.asList(new String(line, StandardCharsets.UTF_8).split("\0")).contains(Main.class.getName());
        } catch (IOException e) {
            return false;
        }
    }

    @Override
    public void close() throws IOException {
        socket.close();
    }
}
