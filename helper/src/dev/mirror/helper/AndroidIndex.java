package dev.mirror.helper;

import android.os.Build;
import java.io.IOException;
import java.nio.file.Path;

/** Tells Android's media store about a new file or folder. Photos and other apps list only what it knows. */
final class AndroidIndex {
    /** A folder with thousands of pictures takes a while. */
    private static final long LIMIT_MS = 120_000;

    private final SystemCommand command;

    AndroidIndex(SystemCommand command) {
        this.command = command;
    }

    /** Returns at once. A list and not a shell line, so the name needs no quotes. */
    void show(Path item) {
        if (Build.VERSION.SDK_INT < 29) return;
        Threads.start("index", () -> {
            try {
                command.run(LIMIT_MS, "/system/bin/content", "call", "--uri", "content://media", "--method", "scan_file",
                    "--arg", item.toString());
            } catch (IOException e) {
                Trace.log("The media store did not hear of a file", e);
            }
        });
    }
}
