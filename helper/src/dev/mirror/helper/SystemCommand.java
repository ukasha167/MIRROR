package dev.mirror.helper;

import java.io.File;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;

/** Runs one of Android's own commands and reads what it prints. */
final class SystemCommand {
    private static final long LIMIT_MS = 1_000;
    private static final int LONGEST_OUTPUT = 64 * 1024;

    private final Timers timers;

    SystemCommand(Timers timers) {
        this.timers = timers;
    }

    /** A list, not a shell line. The output may name the user's network, so it is never logged. */
    String run(String... command) throws IOException {
        return run(LIMIT_MS, command);
    }

    String run(long limitMs, String... command) throws IOException {
        Process process = new ProcessBuilder(command).directory(new File("/")).redirectErrorStream(true).start();
        Timers.Timer limit = timers.after(limitMs, process::destroyForcibly);
        try (InputStream output = process.getInputStream()) {
            process.getOutputStream().close();
            byte[] text = new byte[LONGEST_OUTPUT];
            int length = 0;
            for (int count; length < text.length && (count = output.read(text, length, text.length - length)) > 0;) length += count;
            return new String(text, 0, length, StandardCharsets.UTF_8);
        } finally {
            limit.cancel();
            process.destroyForcibly();
        }
    }
}
