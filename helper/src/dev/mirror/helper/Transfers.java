package dev.mirror.helper;

import java.io.IOException;
import java.nio.file.DirectoryStream;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.HashMap;
import java.util.Map;
import java.util.UUID;
import java.util.function.Consumer;

/** The transfers in one folder of the phone. Each belongs to one connection at a time. */
final class Transfers {
    private static final String PREFIX = ".mirror-transfer-";
    /** An app may read a file long after it was dropped, for example when it sends it later. */
    private static final long SHARED_KEPT_MS = 24L * 60 * 60 * 1000;
    private static final long KEPT_MS = 7L * 24 * 60 * 60 * 1000;
    /** A connection whose network died may still write its last block. */
    private static final long HANDOVER_MS = 5_000;

    private final Path goal;
    /** For files that apps get, out of the user's sight. */
    private final Path shared;
    /** Tells Android about a new file or folder, so that Photos and Files show it. */
    private final Consumer<Path> index;
    private final Map<UUID, Runnable> owners = new HashMap<>();

    Transfers(Path goal, Path shared, Consumer<Path> index) {
        this.goal = goal;
        this.shared = shared;
        this.index = index;
    }

    /** Ends the connection that had this transfer, waits for it, and gives the transfer to the caller. */
    Transfer open(UUID id, Runnable abortOwner) throws IOException {
        return open(id, goal, goal.resolve(PREFIX + id), abortOwner);
    }

    /** The same for a file that an app wants. Its item ends in a folder of its own. */
    Transfer openShared(UUID id, Runnable abortOwner) throws IOException {
        Path folder = Files.createDirectories(shared.resolve(id.toString()));
        return open(id, folder, folder.resolve(PREFIX + id), abortOwner);
    }

    private Transfer open(UUID id, Path end, Path folder, Runnable abortOwner) throws IOException {
        claim(id, abortOwner);
        try {
            return new Transfer(end, folder);
        } catch (IOException | RuntimeException e) {
            close(id);
            throw e;
        }
    }

    private synchronized void claim(UUID id, Runnable abortOwner) throws IOException {
        Runnable old = owners.get(id);
        if (old != null) old.run();
        long end = System.nanoTime() / 1_000_000 + HANDOVER_MS;
        while (owners.containsKey(id)) {
            long left = end - System.nanoTime() / 1_000_000;
            if (left <= 0) throw new IOException("Another connection still writes this transfer.");
            try {
                wait(left);
            } catch (InterruptedException e) {
                throw new IOException("The helper stops.");
            }
        }
        owners.put(id, abortOwner);
    }

    /** The owner calls this once it writes nothing more. */
    synchronized void close(UUID id) {
        owners.remove(id);
        notifyAll();
    }

    /** For a path that is gone, Android forgets what it knew of it. */
    void show(Path item) {
        index.accept(item);
    }

    /** Deletes transfers that nobody went on with for a week. Opening one makes it new again. */
    void sweep() {
        sweep(goal, PREFIX + "*", KEPT_MS);
        if (Files.isDirectory(shared)) sweep(shared, "*", SHARED_KEPT_MS);
    }

    private void sweep(Path place, String names, long keptMs) {
        long oldest = System.currentTimeMillis() - keptMs;
        try (DirectoryStream<Path> folders = Files.newDirectoryStream(place, names)) {
            for (Path folder : folders) {
                if (Files.getLastModifiedTime(folder).toMillis() >= oldest) continue;
                Transfer.delete(folder);
                if (place == goal) show(folder);
            }
        } catch (IOException | java.nio.file.DirectoryIteratorException e) {
            Trace.log("Old transfers stay", e);
        }
    }
}
