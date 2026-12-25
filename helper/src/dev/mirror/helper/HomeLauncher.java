package dev.mirror.helper;

import dev.mirror.link.LinkMessages.HomeOutcome;
import dev.mirror.link.LinkMessages.HomeResult;
import java.io.File;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import java.util.function.Consumer;
import java.util.function.IntConsumer;
import java.util.function.IntFunction;

/** Runs Android's own command for starting an activity, one short process for each call. */
final class HomeLauncher implements HomeScreen {
    /** Fixed here: the network never names what the helper starts. */
    static final String COMPONENT = "dev.mirror.companion/.home.HomeActivity";
    static final long LIMIT_MS = 5_000;
    /** The answer is a few short lines. The rest is read and dropped. */
    private static final int LONGEST_ANSWER = 4096;

    private final Timers timers;
    private final IntFunction<List<String>> command;
    private final IntConsumer reorder;
    private final Set<Process> running = new HashSet<>();
    private boolean stopped;

    /**
     * reorder puts a Home that runs already in front, at once and without Android's animation. That one takes 0.25 s
     * and shows the last app sliding away, also over an app that the user opens meanwhile. The command cannot turn
     * it off: Android ignores FLAG_ACTIVITY_NO_ANIMATION when the wallpaper comes up too.
     */
    HomeLauncher(Timers timers, IntConsumer reorder) {
        this(timers, HomeLauncher::command, reorder);
    }

    /** Tests run another command. */
    HomeLauncher(Timers timers, IntFunction<List<String>> command, IntConsumer reorder) {
        this.timers = timers;
        this.reorder = reorder;
        this.command = command;
    }

    /**
     * A list, not a shell line. {@code am} is a shell script around the same program. The address
     * gives each display its own Home, and single top keeps the one that is there.
     */
    static List<String> command(int displayId) {
        return Arrays.asList("/system/bin/cmd", "activity", "start-activity",
            "--display", Integer.toString(displayId), "--activity-single-top", "-d", "mirror-home:" + displayId, "-n", COMPONENT);
    }

    @Override
    public void open(int displayId, Consumer<HomeResult> answer) {
        Threads.start("home", () -> {
            try {
                reorder.accept(displayId);
            } catch (RuntimeException e) {
                Trace.log("Home comes with Android's animation", e);
            }
            // Starts Home where there is none. One in front hears that the user pressed Home.
            answer.accept(run(command.apply(displayId)));
        });
    }

    /** Ends what still runs, for a helper that stops. */
    synchronized void stop() {
        stopped = true;
        for (Process process : running) process.destroyForcibly();
    }

    private HomeResult run(List<String> arguments) {
        Process process = null;
        Timers.Timer limit = null;
        try {
            process = launch(arguments);
            limit = timers.after(LIMIT_MS, process::destroyForcibly);
            String output = read(process.getInputStream());
            return result(process.waitFor(), output);
        } catch (IOException e) {
            return new HomeResult(HomeOutcome.FAILED, "The start command failed: " + e.getMessage());
        } catch (InterruptedException e) {
            return new HomeResult(HomeOutcome.FAILED, "The helper stops.");
        } finally {
            if (limit != null) limit.cancel();
            if (process != null) end(process);
        }
    }

    private synchronized Process launch(List<String> arguments) throws IOException {
        if (stopped) throw new IOException("the helper stops");
        ProcessBuilder builder = new ProcessBuilder(arguments);
        builder.directory(new File("/"));
        builder.redirectInput(new File("/dev/null"));
        builder.redirectErrorStream(true);
        Process process = builder.start();
        running.add(process);
        return process;
    }

    private synchronized void end(Process process) {
        process.destroyForcibly();
        running.remove(process);
    }

    private static String read(InputStream output) throws IOException {
        byte[] kept = new byte[LONGEST_ANSWER];
        byte[] rest = new byte[512];
        int length = 0;
        while (true) {
            boolean full = length == kept.length;
            int count = full ? output.read(rest) : output.read(kept, length, kept.length - length);
            if (count < 0) return new String(kept, 0, length, StandardCharsets.UTF_8);
            if (!full) length += count;
        }
    }

    /**
     * Android prints "Error type 3" and "Error: Activity class {...} does not exist." when the app is
     * missing, disabled or too old to have Mirror Home. Other refusals start with "Error" or
     * "Exception". Not every Android version sets the exit code.
     */
    static HomeResult result(int exitCode, String output) {
        String problem = null;
        for (String line : output.split("\n")) {
            String text = line.trim();
            if (text.equals("Error type 3") || text.startsWith("Error: Activity class") && text.endsWith("does not exist.")) {
                return new HomeResult(HomeOutcome.NOT_INSTALLED, "The phone has no " + COMPONENT + ".");
            }
            if (problem == null && (text.startsWith("Error") || text.contains("Exception"))) problem = text;
        }
        if (problem == null && exitCode == 0) return new HomeResult(HomeOutcome.OPENED, "");
        if (problem == null) problem = "The start command exited with " + exitCode + ". Expected 0.";
        return new HomeResult(HomeOutcome.FAILED, ControlConnection.shorten(problem));
    }
}
