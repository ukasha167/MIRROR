package dev.mirror.helper;

import dev.mirror.link.LinkMessages.BlockSaved;
import dev.mirror.link.LinkMessages.Channel;
import dev.mirror.link.LinkMessages.DropTransfer;
import dev.mirror.link.LinkMessages.ErrorCode;
import dev.mirror.link.LinkMessages.Failure;
import dev.mirror.link.LinkMessages.FileBlock;
import dev.mirror.link.LinkMessages.FileHeld;
import dev.mirror.link.LinkMessages.FileOutcome;
import dev.mirror.link.LinkMessages.FileResult;
import dev.mirror.link.LinkMessages.FinishFile;
import dev.mirror.link.LinkMessages.FinishTransfer;
import dev.mirror.link.LinkMessages.MakeFolder;
import dev.mirror.link.LinkMessages.OfferFile;
import dev.mirror.link.LinkMessages.OpenTransfer;
import dev.mirror.link.LinkMessages.Ping;
import dev.mirror.link.LinkMessages.TransferFinished;
import dev.mirror.link.LinkMessages.TransferOpened;
import java.nio.file.Files;
import java.util.List;

/** The files channel over real TLS connections on this computer. */
public final class TransferLinkTest {
    private static TestMac.Link open(ConnectionTest test) throws Exception {
        TestMac.Link files = test.mac.open(Channel.FILES, TestMac.NONE);
        files.send(new OpenTransfer(TransferTest.ID));
        return files;
    }

    private static FileBlock block(long request, byte[] file, int index) {
        byte[] data = TransferTest.block(file, index);
        return new FileBlock(request, index, TransferTest.hash(data), data);
    }

    public static void aFileGoesOnOverASecondConnection() throws Exception {
        ConnectionTest.withHelper(test -> {
            byte[] film = TransferTest.data(2 * Transfer.BLOCK + 77, 6);
            TestMac.Link first = open(test);
            Check.isTrue(!first.next(TransferOpened.class).resumed, "new");
            first.send(new OfferFile(1, "film.mp4", film.length, TransferTest.TIME));
            Check.equal(0, first.next(FileHeld.class).hashes.length);
            first.send(block(1, film, 0));
            Check.equal(0L, first.next(BlockSaved.class).index);

            // The first connection is still open, as after a change of network.
            TestMac.Link second = open(test);
            Check.isTrue(second.next(TransferOpened.class).resumed, "resumed");
            Check.isTrue(first.ends(), "the first one ends");
            second.send(new OfferFile(9, "film.mp4", film.length, TransferTest.TIME));
            Check.equal(TransferTest.hash(TransferTest.block(film, 0)), second.next(FileHeld.class).hashes);
            second.send(block(9, film, 1));
            second.send(block(9, film, 2));
            second.send(new FinishFile(9));
            Check.equal(FileOutcome.DONE, second.next(FileResult.class).outcome);
            second.send(new FinishTransfer(1));
            Check.equal("film.mp4", second.next(TransferFinished.class).savedName);
            Check.equal(film, Files.readAllBytes(test.goal.resolve("film.mp4")));
            Check.equal(List.of(test.goal.resolve("film.mp4")), test.shown);
            second.send(new DropTransfer());
            Check.isTrue(second.ends(), "the helper closes");
            Check.equal(1, test.goal.toFile().list().length);
        });
    }

    public static void oneBadFileDoesNotStopTheOthers() throws Exception {
        ConnectionTest.withHelper(test -> {
            TestMac.Link files = open(test);
            byte[] small = {1, 2, 3};
            // All of it without waiting for an answer.
            files.send(new MakeFolder(1, "Trip/empty"));
            files.send(new OfferFile(2, "Trip/../../bad", 3, 0));
            files.send(block(2, small, 0));
            files.send(new FinishFile(2));
            files.send(new OfferFile(3, "Trip/broken", 3, 0));
            files.send(new FileBlock(3, 0, new byte[32], small));
            files.send(new FinishFile(3));
            files.send(new OfferFile(4, "Trip/good", 3, 0));
            files.send(block(4, small, 0));
            files.send(new FinishFile(4));
            files.send(new FinishTransfer(3));
            files.send(new FinishTransfer(1));
            FileOutcome[] expected = {FileOutcome.DONE, FileOutcome.BAD_NAME, FileOutcome.BAD_BLOCK, FileOutcome.DONE};
            for (int i = 0; i < expected.length; i++) {
                FileResult result = files.next(FileResult.class);
                Check.equal((long) i + 1, result.request);
                Check.equal(expected[i], result.outcome);
            }
            TransferFinished refused = files.next(TransferFinished.class);
            Check.isTrue(refused.outcome == FileOutcome.FAILED && refused.detail.contains("Expected 3"), refused.detail);
            Check.equal("Trip", files.next(TransferFinished.class).savedName);
            Check.equal(small, Files.readAllBytes(test.goal.resolve("Trip/good")));
        });
    }

    public static void aWrongOrderEndsTheConnection() throws Exception {
        ConnectionTest.withHelper(test -> {
            TestMac.Link files = test.mac.open(Channel.FILES, TestMac.NONE);
            files.send(new FinishTransfer(0));
            Check.equal(ErrorCode.UNEXPECTED_MESSAGE, files.next(Failure.class).code);
            Check.isTrue(files.ends(), "closed");
            files = open(test);
            files.next(TransferOpened.class);
            files.send(new Ping(1, 1));
            Check.equal(ErrorCode.UNEXPECTED_MESSAGE, files.next(Failure.class).code);
            Check.isTrue(files.ends(), "closed");
            // The transfer is free again.
            Check.isTrue(open(test).next(TransferOpened.class).resumed, "resumed");
        });
    }
}
