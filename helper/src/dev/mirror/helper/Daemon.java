package dev.mirror.helper;

import android.net.LocalServerSocket;
import android.net.LocalSocket;
import android.os.Build;
import android.system.ErrnoException;
import android.system.Os;
import android.system.OsConstants;
import android.util.Log;
import dev.mirror.link.LinkMessages.EndReason;
import java.io.File;
import java.io.FileDescriptor;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.security.GeneralSecurityException;
import java.util.Base64;

/** The process that stays: runs the helper and answers the commands of ManagementClient. */
final class Daemon {
    static final String TAKEN = "Another helper started at the same time.";
    private static final int COMMAND_MS = 2_000;
    private static final long CHILDREN_MS = 4_000;

    private final LocalServerSocket name;
    private final Helper helper;
    private final ScrcpyStarter children;
    private final HomeLauncher home;
    private final Announcer announcer;
    private final MacPage page;
    private final HelperFiles files;
    private final String macHash;
    private final String certificate;

    /** Fails when another helper runs, no Mac is paired or no port is free. */
    Daemon(HelperFiles files) throws IOException, GeneralSecurityException {
        this.files = files;
        Trace.to(line -> Log.i("MirrorHelper", line));
        try {
            name = new LocalServerSocket(ManagementClient.NAME);
        } catch (IOException e) {
            throw new IOException(TAKEN);
        }
        files.removeLeftovers();
        Identity identity = Identity.load(files);
        macHash = Commands.hash(identity.mac);
        certificate = Base64.getEncoder().encodeToString(identity.phone.getEncoded());
        Timers timers = new SystemTimers();
        children = new ScrcpyStarter(files, timers);
        AndroidTasks tasks = new AndroidTasks();
        AndroidScreen screen = new AndroidScreen(tasks);
        home = new HomeLauncher(timers, screen::showHome);
        SystemCommand command = new SystemCommand(timers);
        Path download = Paths.get("/storage/emulated/0/Download");
        AndroidShare apps = new AndroidShare(tasks, screen, command);
        Share share = new Share(apps, download, TaskWorkers.worker("share"), TaskWorkers.worker("recents"));
        page = new MacPage(new AndroidPage(apps), share, new NetworkNeighbour(words -> command.run(2_000, words)), TaskWorkers.worker("page"), timers);
        PhoneParts phone = new PhoneParts(home, tasks, screen, new AndroidData(command),
            new AndroidSound(command), new AndroidApps(command, timers),
            new SharedKeyboard(new AndroidKeyboard(command), TaskWorkers.worker("keyboard"), timers), hasHardKeys(),
            share, new AndroidControls(command),
            new Continuity(new AndroidContinuity(), new AndroidCallSound(), TaskWorkers.worker("continuity"), timers), page);
        Transfers transfers = new Transfers(download, files.shared, new AndroidIndex(command)::show);
        // On a thread of its own: a large folder takes time, and nothing waits for it.
        Threads.start("sweep", transfers::sweep);
        helper = new Helper(identity, timers, children, phone, TcpCork::new, transfers, OwnScreen::read,
            Helper.PORT, Commands.VERSION, Build.MODEL);
        announcer = new Announcer(new AndroidAnnouncer(), helper.port(), TaskWorkers.worker("announce"), timers, page::appRuns);
    }

    /**
     * Before Android 15 a keyboard cannot belong to one display, and the keys would go to the phone's own screen. Some
     * phones do not let the shell user make one, and scrcpy-server ends when it fails.
     */
    private static boolean hasHardKeys() {
        return Build.VERSION.SDK_INT >= 35 && new File("/dev/uhid").canWrite();
    }

    /** Runs until a command stops the helper. */
    void run() throws IOException, InterruptedException {
        helper.start();
        page.start(new Owner());
        announcer.start();
        System.out.println(status().line());
        System.out.flush();
        closeOutput();
        while (true) {
            try (LocalSocket client = name.accept()) {
                answer(client);
            } catch (IOException | RuntimeException e) {
                Trace.log("A command failed", e);
            }
        }
    }

    private void answer(LocalSocket client) throws IOException, InterruptedException {
        if (client.getPeerCredentials().getUid() != android.os.Process.myUid()) return;
        client.setSoTimeout(COMMAND_MS);
        while (true) {
            int command = client.getInputStream().read();
            if (command == ManagementClient.STOP) {
                end();
            }
            if (command != ManagementClient.STATUS) return;
            client.getOutputStream().write((status().line() + "\n").getBytes(StandardCharsets.US_ASCII));
        }
    }

    private void end() throws InterruptedException {
        helper.stop();
        home.stop();
        children.awaitExit(CHILDREN_MS);
        // The kernel closes the socket now, which tells a waiting caller that this process is gone.
        Runtime.getRuntime().halt(0);
    }

    /** What the user may do from the app. */
    private final class Owner implements MacPage.Owner {
        @Override
        public int sessions() {
            return helper.sessions.count();
        }

        @Override
        public void endSessions(EndReason reason) {
            helper.sessions.endAll(reason);
        }

        @Override
        public void forget() {
            try {
                files.forget();
                end();
            } catch (IOException e) {
                throw new IllegalStateException("The keys stay on the phone.", e);
            } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
            }
        }
    }

    private Status status() {
        return new Status(Commands.VERSION, macHash, helper.port(), android.os.Process.myPid(),
            helper.sessions.count(), certificate);
    }

    /** The command that started this process waits for the end of its output. */
    private static void closeOutput() throws IOException {
        try {
            FileDescriptor nothing = Os.open("/dev/null", OsConstants.O_RDWR, 0);
            Os.dup2(nothing, 1);
            Os.close(nothing);
        } catch (ErrnoException e) {
            throw new IOException("Could not detach the output: " + e.getMessage());
        }
    }
}
