package dev.mirror.helper;

import dev.mirror.helper.Transfer.BadBlockException;
import dev.mirror.helper.Transfer.Held;
import dev.mirror.helper.Transfer.NoSpaceException;
import dev.mirror.helper.TransferPath.BadNameException;
import dev.mirror.link.FrameReader;
import dev.mirror.link.LinkMessage;
import dev.mirror.link.LinkMessages.BlockSaved;
import dev.mirror.link.LinkMessages.FetchFile;
import dev.mirror.link.LinkMessages.FileBlock;
import dev.mirror.link.LinkMessages.FileHeld;
import dev.mirror.link.LinkMessages.FileOutcome;
import dev.mirror.link.LinkMessages.FileResult;
import dev.mirror.link.LinkMessages.FinishFile;
import dev.mirror.link.LinkMessages.FinishTransfer;
import dev.mirror.link.LinkMessages.MakeFolder;
import dev.mirror.link.LinkMessages.OfferFile;
import dev.mirror.link.LinkMessages.OpenShared;
import dev.mirror.link.LinkMessages.OpenTransfer;
import dev.mirror.link.LinkMessages.TransferFinished;
import dev.mirror.link.LinkMessages.TransferOpened;
import java.io.IOException;
import java.io.OutputStream;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.HashMap;
import java.util.Map;
import java.util.UUID;

/**
 * Answers the messages of one files channel, in their order and on the reading thread. The Mac may send ahead,
 * so it has to read the answers meanwhile.
 */
final class FilesConnection {
    /** A block takes 14 s at 0.3 MB/s. A Mac that is silent for longer is gone, and the phone shall sleep. */
    static final long SILENCE_MS = 60_000;
    static final int MOST_OFFERS = 1024;

    private final Transfers transfers;
    private final Share share;
    private final MacPage page;
    private final Timers timers;
    private final OutputStream out;
    private final Runnable abort;
    private final Map<Long, Transfer.Incoming> offers = new HashMap<>();
    private Transfer transfer;
    private UUID id;
    private boolean isShared;
    private boolean isDropped;

    FilesConnection(Transfers transfers, Share share, MacPage page, Timers timers, OutputStream out, Runnable abort) {
        this.transfers = transfers;
        this.share = share;
        this.page = page;
        this.timers = timers;
        this.out = out;
        this.abort = abort;
    }

    /** Returns null when the Mac is done here, and otherwise what it did wrong. */
    String serve(FrameReader reader) throws IOException {
        try {
            while (true) {
                Timers.Timer silence = timers.after(SILENCE_MS, abort);
                LinkMessage message;
                try {
                    message = reader.next();
                } finally {
                    silence.cancel();
                }
                if (message == null) return null;
                String mistake = answer(message);
                if (mistake != null || isDropped) return mistake;
            }
        } finally {
            if (id != null) transfers.close(id);
        }
    }

    private String answer(LinkMessage message) throws IOException {
        if (message instanceof OpenTransfer) return open(((OpenTransfer) message).transfer, false);
        if (message instanceof OpenShared) return open(((OpenShared) message).file, true);
        if (message instanceof FetchFile) return new FileFetch(share, page, timers, this::send, abort).run((FetchFile) message);
        if (transfer == null) return message.type() + " arrived before OPEN_TRANSFER.";
        switch (message.type()) {
            case OFFER_FILE: return offer((OfferFile) message);
            case FILE_BLOCK: write((FileBlock) message); return null;
            case FINISH_FILE: finish(((FinishFile) message).request); return null;
            case MAKE_FOLDER: makeFolder((MakeFolder) message); return null;
            case FINISH_TRANSFER: finishTransfer(((FinishTransfer) message).files); return null;
            case DROP_TRANSFER: drop(); isDropped = true; return null;
            default: return message.type() + " arrived after Welcome.";
        }
    }

    private String open(UUID wanted, boolean forApp) throws IOException {
        if (transfer != null) return "A second transfer was opened. Expected one for each connection.";
        transfer = forApp ? transfers.openShared(wanted, abort) : transfers.open(wanted, abort);
        isShared = forApp;
        id = wanted;
        send(new TransferOpened(transfer.isResumed(), transfer.savedName()));
        return null;
    }

    private String offer(OfferFile message) throws IOException {
        if (offers.size() >= MOST_OFFERS) return "More than " + MOST_OFFERS + " files are open.";
        attempt(message.request, () -> {
            Transfer.Incoming file = transfer.offer(message.path, message.size, message.modifiedMs);
            Held held = file.held();
            if (!held.complete) offers.put(message.request, file);
            send(new FileHeld(message.request, held.complete, held.hashes));
        });
        return null;
    }

    private void write(FileBlock block) throws IOException {
        Transfer.Incoming file = offers.get(block.request);
        // Its FileResult is on the way, and the Mac sent this before it arrived.
        if (file == null) return;
        attempt(block.request, () -> {
            file.write(block.index, block.hash, block.data);
            send(new BlockSaved(block.request, block.index));
        });
    }

    private void finish(long request) throws IOException {
        Transfer.Incoming file = offers.get(request);
        if (file == null) return;
        attempt(request, () -> {
            file.finish();
            offers.remove(request);
            send(new FileResult(request, FileOutcome.DONE, ""));
        });
    }

    private void makeFolder(MakeFolder message) throws IOException {
        attempt(message.request, () -> {
            transfer.makeFolder(message.path);
            send(new FileResult(message.request, FileOutcome.DONE, ""));
        });
    }

    private void finishTransfer(long files) throws IOException {
        TransferFinished answer;
        try {
            Path item = transfer.finish(files);
            if (isShared) share.arrived(id, item);
            else transfers.show(item);
            long size = Files.isRegularFile(item) ? item.toFile().length() : SharedFile.UNKNOWN_SIZE;
            page.moved(new SharedFile(id, item.getFileName().toString(), "", size), true, !isShared);
            answer = new TransferFinished(FileOutcome.DONE, item.getFileName().toString(), "");
        } catch (IOException e) {
            answer = new TransferFinished(FileOutcome.FAILED, "", ControlConnection.shorten(reason(e)));
        }
        send(answer);
    }

    private void drop() throws IOException {
        Path folder = transfer.drop();
        if (!isShared) transfers.show(folder);
    }

    private interface Step {
        void run() throws IOException, BadNameException, NoSpaceException, BadBlockException;
    }

    /** A problem with one file ends that file, not the connection. */
    private void attempt(long request, Step step) throws IOException {
        FileOutcome outcome;
        Exception problem;
        try {
            step.run();
            return;
        } catch (LostConnectionException e) {
            throw e;
        } catch (BadNameException e) {
            outcome = FileOutcome.BAD_NAME;
            problem = e;
        } catch (NoSpaceException e) {
            outcome = FileOutcome.NO_SPACE;
            problem = e;
        } catch (BadBlockException e) {
            outcome = FileOutcome.BAD_BLOCK;
            problem = e;
        } catch (IOException e) {
            outcome = String.valueOf(e.getMessage()).contains("ENOSPC") ? FileOutcome.NO_SPACE : FileOutcome.FAILED;
            problem = e;
        }
        offers.remove(request);
        send(new FileResult(request, outcome, ControlConnection.shorten(reason(problem))));
    }

    /** A file system's error may hold only a path. */
    static String reason(Exception e) {
        return e instanceof java.nio.file.FileSystemException ? e.getClass().getSimpleName() + ": " + e.getMessage() : String.valueOf(e.getMessage());
    }

    private void send(LinkMessage message) throws LostConnectionException {
        try {
            out.write(message.frame());
            out.flush();
        } catch (IOException e) {
            throw new LostConnectionException(e);
        }
    }

    /** The network failed, not the phone's storage. */
    static final class LostConnectionException extends IOException {
        private static final long serialVersionUID = 1;

        LostConnectionException(IOException cause) {
            super(cause);
        }
    }
}
