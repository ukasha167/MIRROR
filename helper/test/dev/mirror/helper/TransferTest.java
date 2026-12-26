package dev.mirror.helper;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.attribute.FileTime;
import java.util.Arrays;
import java.util.Random;
import java.util.UUID;
import java.util.stream.Stream;

/** Files on their way to the phone, in a folder of this computer. */
public final class TransferTest {
    static final UUID ID = new UUID(1, 2);
    static final long TIME = 1_700_000_000_000L;

    interface Body {
        void run(Path goal, Transfers transfers) throws Exception;
    }

    static void inFolder(Body body) throws Exception {
        Path goal = Files.createTempDirectory("mirror-transfer-test");
        try {
            body.run(goal, new Transfers(goal, goal.resolveSibling("shared-of-" + goal.getFileName()), item -> {}));
        } finally {
            Transfer.delete(goal);
        }
    }

    static byte[] data(int size, int seed) {
        byte[] data = new byte[size];
        new Random(seed).nextBytes(data);
        return data;
    }

    static byte[] hash(byte[] data) {
        return Transfer.sha256(data, data.length);
    }

    static byte[] block(byte[] file, int index) {
        return Arrays.copyOfRange(file, index * Transfer.BLOCK, Math.min(file.length, (index + 1) * Transfer.BLOCK));
    }

    private static void write(Transfer.Incoming file, byte[] data, int... blocks) throws Exception {
        for (int index : blocks) file.write(index, hash(block(data, index)), block(data, index));
    }

    private static void put(Transfer transfer, String path, byte[] data) throws Exception {
        Transfer.Incoming file = transfer.offer(path, data.length, TIME);
        file.held();
        for (int index = 0; index * (long) Transfer.BLOCK < data.length; index++) write(file, data, index);
        file.finish();
    }

    /** What a user sees in the folder. */
    static String visible(Path goal) throws Exception {
        try (Stream<Path> all = Files.list(goal)) {
            return all.map(path -> path.getFileName().toString()).filter(name -> !name.startsWith(".")).sorted()
                .collect(java.util.stream.Collectors.joining(", "));
        }
    }

    public static void aFileGoesOnAfterItsLastWholeBlock() throws Exception {
        inFolder((goal, transfers) -> {
            byte[] data = data(2 * Transfer.BLOCK + 10, 1);
            Transfer first = transfers.open(ID, () -> {});
            Check.isTrue(!first.isResumed(), "new");
            Transfer.Incoming file = first.offer("film.mp4", data.length, TIME);
            Check.equal(0, file.held().hashes.length);
            write(file, data, 0, 1);
            // The phone stopped inside the third block.
            Path part = goal.resolve(".mirror-transfer-" + ID + "/part/film.mp4");
            Files.write(part, new byte[] {1, 2, 3}, java.nio.file.StandardOpenOption.APPEND);
            transfers.close(ID);
            Check.equal("", visible(goal));

            Transfer second = transfers.open(ID, () -> {});
            Check.isTrue(second.isResumed(), "resumed");
            file = second.offer("film.mp4", data.length, TIME);
            byte[] hashes = file.held().hashes;
            Check.equal(2 * Transfer.HASH, hashes.length);
            Check.equal(hash(block(data, 1)), Arrays.copyOfRange(hashes, Transfer.HASH, 2 * Transfer.HASH));
            Transfer.Incoming early = file;
            Check.fails("ended after", early::finish);
            write(file, data, 2);
            Check.equal(3 * Transfer.HASH, file.held().hashes.length);
            file.finish();
            Check.isTrue(second.offer("film.mp4", data.length, TIME).held().complete, "whole");
            Check.isTrue(!second.offer("film.mp4", data.length, TIME + 60_000).held().complete, "a newer version is another file");
            Path saved = second.finish(1);
            Check.equal(goal.resolve("film.mp4"), saved);
            Check.equal(data, Files.readAllBytes(saved));
            Check.equal(TIME, Files.getLastModifiedTime(saved).toMillis());
        });
    }

    public static void aChangedFileReplacesWhatIsHeld() throws Exception {
        inFolder((goal, transfers) -> {
            Transfer transfer = transfers.open(ID, () -> {});
            byte[] old = data(3 * Transfer.BLOCK, 2);
            write(transfer.offer("a.bin", old.length, TIME), old, 0, 1, 2);
            byte[] now = data(3 * Transfer.BLOCK, 3);
            System.arraycopy(old, 0, now, 0, Transfer.BLOCK);
            Transfer.Incoming file = transfer.offer("a.bin", now.length, TIME + 5_000);
            write(file, now, 1);
            Check.fails("ended after", file::finish);
            write(file, now, 2);
            file.finish();
            Check.equal(now, Files.readAllBytes(transfer.finish(1)));
        });
    }

    public static void badBlocksAreRefused() throws Exception {
        inFolder((goal, transfers) -> {
            Transfer transfer = transfers.open(ID, () -> {});
            byte[] data = data(Transfer.BLOCK + 5, 4);
            Transfer.Incoming file = transfer.offer("a.bin", data.length, TIME);
            Check.fails("does not fit its data", () -> file.write(0, hash(new byte[1]), block(data, 0)));
            Check.fails("does not fit its data", () -> file.write(0, new byte[0], block(data, 0)));
            Check.fails("leaves a hole", () -> write(file, data, 1));
            Check.fails("Expected 5", () -> file.write(1, hash(new byte[6]), new byte[6]));
            Check.fails("starts at", () -> file.write(2, hash(new byte[0]), new byte[0]));
            Check.fails("starts at", () -> file.write(0xffffffffL, hash(new byte[5]), new byte[5]));
            Check.fails("Expected 0 to 2^54", () -> transfer.offer("b", -1, TIME));
        });
    }

    public static void namesFromTheNetworkStayInTheFolder() throws Exception {
        inFolder((goal, transfers) -> {
            Transfer transfer = transfers.open(ID, () -> {});
            for (String path : new String[] {"", "/etc/passwd", "../a", "Trip/../../a", "Trip//a", "Trip/", ".", "a\0b", "a:b", "a\\b", "a\nb",
                    "x".repeat(241), "\u0628".repeat(121), "a/".repeat(64) + "a"}) {
                Check.fails("Expected", () -> {
                    try {
                        transfer.offer(path, 1, TIME);
                    } catch (TransferPath.BadNameException e) {
                        throw new Exception("Expected " + e.getMessage());
                    }
                });
            }
            put(transfer, "\u0628".repeat(120), new byte[] {1});
            Check.equal(1L, Files.size(transfer.finish(1)));
        });
    }

    public static void aFolderAppearsWholeAndUnderAFreeName() throws Exception {
        inFolder((goal, transfers) -> {
            Files.createDirectory(goal.resolve("Trip v1.2"));
            Transfer transfer = transfers.open(ID, () -> {});
            put(transfer, "Trip v1.2/a.jpg", data(100, 5));
            put(transfer, "Trip v1.2/day 1/b.jpg", new byte[0]);
            transfer.makeFolder("Trip v1.2/empty");
            Check.fails("has 2 whole files. Expected 3", () -> transfer.finish(3));
            Check.equal("Trip v1.2", visible(goal));
            Check.equal("", transfer.savedName());
            Path saved = transfer.finish(2);
            Check.equal("Trip v1.2, Trip v1.2 (1)", visible(goal));
            Check.isTrue(Files.isDirectory(saved.resolve("empty")) && Files.exists(saved.resolve("day 1/b.jpg")), "its content");
            transfers.close(ID);

            // The answer got lost, and the Mac asks again.
            Transfer again = transfers.open(ID, () -> {});
            Check.equal("Trip v1.2 (1)", again.savedName());
            Check.equal(saved, again.finish(2));
            again.drop();
            try (Stream<Path> all = Files.list(goal)) {
                Check.equal(2L, all.count());
            }
        });
    }

    public static void aTakenNameGetsANumber() throws Exception {
        inFolder((goal, transfers) -> {
            Check.equal(goal.resolve("a.tar.gz"), TransferPath.free(goal, "a.tar.gz", false));
            for (String name : new String[] {"a.jpg", "a (1).jpg", ".env", "README"}) Files.createFile(goal.resolve(name));
            Check.equal(goal.resolve("a (2).jpg"), TransferPath.free(goal, "a.jpg", false));
            Check.equal(goal.resolve(".env (1)"), TransferPath.free(goal, ".env", false));
            Check.equal(goal.resolve("README (1)"), TransferPath.free(goal, "README", false));
        });
    }

    public static void aSmallFileThatWasNotFinishedIsHeldButNotComplete() throws Exception {
        inFolder((goal, transfers) -> {
            Transfer transfer = transfers.open(ID, () -> {});
            byte[] data = data(500, 7);
            write(transfer.offer("a.txt", data.length, TIME), data, 0);
            Transfer.Held held = transfer.offer("a.txt", data.length, TIME).held();
            Check.isTrue(!held.complete, "no date yet");
            Check.equal(hash(data), held.hashes);
            // A longer version was here before.
            byte[] now = data(200, 8);
            Transfer.Incoming file = transfer.offer("a.txt", now.length, TIME);
            write(file, now, 0);
            file.finish();
            Check.isTrue(transfer.offer("a.txt", now.length, TIME).held().complete, "whole");
            Check.equal(now, Files.readAllBytes(transfer.finish(1)));
        });
    }

    public static void aFileThatDoesNotFitIsRefusedAtOnce() throws Exception {
        inFolder((goal, transfers) -> {
            Transfer transfer = transfers.open(ID, () -> {});
            Check.fails("The file needs", () -> transfer.offer("huge.bin", 1L << 53, TIME).held());
        });
    }

    public static void aNewConnectionTakesATransferOver() throws Exception {
        inFolder((goal, transfers) -> {
            boolean[] aborted = {false};
            transfers.open(ID, () -> {
                aborted[0] = true;
                Threads.start("old", () -> {
                    try {
                        Thread.sleep(50);
                    } catch (InterruptedException e) {
                        return;
                    }
                    transfers.close(ID);
                });
            });
            transfers.open(new UUID(3, 4), () -> {});
            transfers.open(ID, () -> {});
            Check.isTrue(aborted[0], "the old one ended first");
        });
    }

    public static void oldTransfersGoAfterAWeek() throws Exception {
        inFolder((goal, transfers) -> {
            put(transfers.open(ID, () -> {}), "a.txt", "x".getBytes(StandardCharsets.UTF_8));
            transfers.open(new UUID(3, 4), () -> {});
            Files.createDirectory(goal.resolve("mine"));
            long eightDays = 8L * 24 * 60 * 60 * 1000;
            for (String old : new String[] {".mirror-transfer-" + ID, "mine"}) {
                Files.setLastModifiedTime(goal.resolve(old), FileTime.fromMillis(System.currentTimeMillis() - eightDays));
            }
            transfers.sweep();
            try (Stream<Path> all = Files.list(goal)) {
                Check.equal(2L, all.count());
            }
            Check.isTrue(Files.exists(goal.resolve("mine")), "only transfers go");
        });
    }
}
