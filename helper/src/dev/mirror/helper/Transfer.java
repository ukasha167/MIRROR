package dev.mirror.helper;

import dev.mirror.helper.TransferPath.BadNameException;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.RandomAccessFile;
import java.nio.charset.StandardCharsets;
import java.nio.file.FileVisitResult;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.nio.file.SimpleFileVisitor;
import java.nio.file.StandardCopyOption;
import java.nio.file.attribute.BasicFileAttributes;
import java.nio.file.attribute.FileTime;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

/**
 * One dropped file or folder on its way to the phone. Everything collects in a hidden folder next to its goal:
 *
 * <pre>
 * Download/.mirror-transfer-ID/part/Trip/a.mp4   what has arrived of a file of several blocks, without holes
 * Download/.mirror-transfer-ID/done/Trip/a.jpg   a whole file
 * Download/.mirror-transfer-ID/saved             the final name, written before the move
 * </pre>
 *
 * finish() moves the whole item at once, so nobody sees half a folder. A Mac that lost the connection opens the
 * same id again and hears what is here.
 *
 * A file of one block goes straight to done. Android's media provider writes down each new file and each move, at
 * about 20 ms for either on a Pixel 7 Pro, and a folder may hold 10,000 files.
 *
 * Not safe for two threads: Transfers gives it to one connection at a time.
 */
final class Transfer {
    static final int BLOCK = 4 << 20;
    static final int HASH = 32;
    /** Android itself needs some room. */
    static final long SPARE_BYTES = 64L << 20;

    /** What the phone holds of an offered file. */
    static final class Held {
        final boolean complete;
        /** SHA-256 of each whole block, one after the other. */
        final byte[] hashes;

        Held(boolean complete, byte[] hashes) {
            this.complete = complete;
            this.hashes = hashes;
        }
    }

    /** The phone has too little room. */
    static final class NoSpaceException extends Exception {
        private static final long serialVersionUID = 1;

        NoSpaceException(String message) {
            super(message);
        }
    }

    /** A block that does not fit the file, or whose hash is wrong. */
    static final class BadBlockException extends Exception {
        private static final long serialVersionUID = 1;

        BadBlockException(String message) {
            super(message);
        }
    }

    private final Path goal;
    private final Path folder;
    private final Path part;
    private final Path done;
    private final Path note;
    private final boolean resumed;

    Transfer(Path goal, Path folder) throws IOException {
        this.goal = goal;
        this.folder = folder;
        part = folder.resolve("part");
        done = folder.resolve("done");
        note = folder.resolve("saved");
        resumed = Files.isDirectory(folder, LinkOption.NOFOLLOW_LINKS);
        Files.createDirectories(part);
        Files.createDirectories(done);
        // The age of the folder decides when it is swept away.
        Files.setLastModifiedTime(folder, FileTime.fromMillis(System.currentTimeMillis()));
    }

    boolean isResumed() {
        return resumed;
    }

    /** The name of the finished item, or "" while there is none. */
    String savedName() throws IOException {
        // The note is older than the move. With something left in done, the move did not happen.
        if (!Files.exists(note) || !names(done).isEmpty()) return "";
        return new String(Files.readAllBytes(note), StandardCharsets.UTF_8);
    }

    /** One file of the item. */
    final class Incoming {
        private final Path unfinished;
        private final Path whole;
        private final long size;
        private final long modifiedMs;

        private Incoming(String[] names, long size, long modifiedMs) {
            whole = resolve(done, names);
            unfinished = size > BLOCK ? resolve(part, names) : whole;
            this.size = size;
            this.modifiedMs = modifiedMs;
        }

        Held held() throws IOException, NoSpaceException {
            if (Files.isRegularFile(whole, LinkOption.NOFOLLOW_LINKS) && Files.size(whole) == size && isSameTime()) {
                return new Held(true, new byte[0]);
            }
            byte[] hashes = Files.exists(unfinished) ? hashes() : new byte[0];
            long here = Math.min(size, (long) (hashes.length / HASH) * BLOCK);
            long room = goal.toFile().getUsableSpace() - SPARE_BYTES;
            if (size - here > room) {
                throw new NoSpaceException("The file needs " + (size - here) + " bytes, and the phone has " + Math.max(0, room) + " free.");
            }
            return new Held(false, hashes);
        }

        /** finish() sets the time last, so a file without it is not finished. Shared storage may keep whole seconds only. */
        private boolean isSameTime() throws IOException {
            return Files.getLastModifiedTime(whole).toMillis() / 1_000 == modifiedMs / 1_000;
        }

        /** The last block of the file may be shorter. Any other short block is not whole yet. */
        private byte[] hashes() throws IOException {
            ByteArrayOutputStream hashes = new ByteArrayOutputStream();
            byte[] block = new byte[BLOCK];
            try (RandomAccessFile file = new RandomAccessFile(unfinished.toFile(), "r")) {
                long length = Math.min(file.length(), size);
                for (long at = 0; at < length; at += BLOCK) {
                    int count = lengthAt(at);
                    if (at + count > length) break;
                    file.readFully(block, 0, count);
                    hashes.write(sha256(block, count));
                }
            }
            return hashes.toByteArray();
        }

        private int lengthAt(long offset) {
            return (int) Math.min(BLOCK, size - offset);
        }

        /**
         * Writes one block and cuts off what is behind it: that belongs to an older version of the file, whose
         * blocks the Mac did not accept.
         */
        void write(long index, byte[] hash, byte[] data) throws IOException, BadBlockException {
            // index is a u32, so this cannot overflow.
            long offset = index * BLOCK;
            if (offset >= size) throw new BadBlockException("Block " + index + " starts at " + offset + ". The file has " + size + " bytes.");
            if (data.length != lengthAt(offset)) {
                throw new BadBlockException("Block " + index + " has " + data.length + " bytes. Expected " + lengthAt(offset) + ".");
            }
            if (!Arrays.equals(hash, sha256(data, data.length))) {
                throw new BadBlockException("The hash of block " + index + " does not fit its data.");
            }
            Files.createDirectories(unfinished.getParent());
            try (RandomAccessFile file = new RandomAccessFile(unfinished.toFile(), "rw")) {
                if (offset > file.length()) {
                    throw new BadBlockException("Block " + index + " leaves a hole. The phone has " + file.length() + " bytes.");
                }
                file.seek(offset);
                file.write(data);
                file.setLength(offset + data.length);
            } catch (IOException e) {
                // Nothing in done may be half a file.
                if (unfinished == whole) Files.deleteIfExists(whole);
                throw e;
            }
        }

        void finish() throws IOException, BadBlockException {
            if (size == 0) {
                Files.createDirectories(unfinished.getParent());
                Files.write(unfinished, new byte[0]);
            }
            long length = Files.exists(unfinished) ? Files.size(unfinished) : 0;
            if (length != size) throw new BadBlockException("The file ended after " + length + " bytes. Expected " + size + ".");
            Files.setLastModifiedTime(unfinished, FileTime.fromMillis(modifiedMs));
            if (unfinished == whole) return;
            Files.createDirectories(whole.getParent());
            Files.move(unfinished, whole, StandardCopyOption.REPLACE_EXISTING);
        }
    }

    /** size and modifiedMs come from the network. */
    Incoming offer(String path, long size, long modifiedMs) throws BadNameException, IOException {
        if (size < 0 || size > (0xffffffffL + 1) * BLOCK) throw new IOException("The file has " + size + " bytes. Expected 0 to 2^54.");
        // FileTime takes any number, but a file system does not. 4102444800000 is the year 2100.
        long time = modifiedMs < 0 || modifiedMs > 4_102_444_800_000L ? 0 : modifiedMs;
        return new Incoming(TransferPath.split(path), size, time);
    }

    /** For a folder without files. The others come with their files. */
    void makeFolder(String path) throws BadNameException, IOException {
        Files.createDirectories(resolve(done, TransferPath.split(path)));
    }

    /**
     * Moves the item to a free name and returns its path. Doing it again returns the same path. files is what the
     * Mac expects, so that a missing file is never kept quiet. The unfinished ones are left out.
     */
    Path finish(long files) throws IOException {
        String saved = savedName();
        if (!saved.isEmpty()) return goal.resolve(saved);
        long whole = countFiles(done);
        if (whole != files) throw new IOException("The phone has " + whole + " whole files. Expected " + files + ".");
        List<Path> items = names(done);
        if (items.size() != 1) throw new IOException("The transfer holds " + items.size() + " items. Expected 1.");
        Path item = items.get(0);
        Path target = TransferPath.free(goal, item.getFileName().toString(), Files.isDirectory(item, LinkOption.NOFOLLOW_LINKS));
        Files.write(note, target.getFileName().toString().getBytes(StandardCharsets.UTF_8));
        // Fails when another program took the name meanwhile.
        Files.move(item, target);
        return target;
    }

    /** Takes away what is kept here, and returns where it was. The finished item stays. */
    Path drop() throws IOException {
        delete(folder);
        return folder;
    }

    static void delete(Path folder) throws IOException {
        Files.walkFileTree(folder, new SimpleFileVisitor<Path>() {
            @Override
            public FileVisitResult visitFile(Path file, BasicFileAttributes attributes) throws IOException {
                Files.delete(file);
                return FileVisitResult.CONTINUE;
            }

            @Override
            public FileVisitResult postVisitDirectory(Path directory, IOException error) throws IOException {
                if (error != null) throw error;
                Files.delete(directory);
                return FileVisitResult.CONTINUE;
            }
        });
    }

    private static Path resolve(Path start, String[] names) {
        Path path = start;
        for (String name : names) path = path.resolve(name);
        return path;
    }

    private static List<Path> names(Path directory) throws IOException {
        List<Path> names = new ArrayList<>();
        try (java.nio.file.DirectoryStream<Path> entries = Files.newDirectoryStream(directory)) {
            for (Path entry : entries) names.add(entry);
        }
        return names;
    }

    private static long countFiles(Path directory) throws IOException {
        try (java.util.stream.Stream<Path> all = Files.walk(directory)) {
            return all.filter(path -> !Files.isDirectory(path, LinkOption.NOFOLLOW_LINKS)).count();
        }
    }

    static byte[] sha256(byte[] data, int length) {
        try {
            MessageDigest digest = MessageDigest.getInstance("SHA-256");
            digest.update(data, 0, length);
            return digest.digest();
        } catch (NoSuchAlgorithmException e) {
            // Every Java and every Android has it.
            throw new IllegalStateException(e);
        }
    }
}
