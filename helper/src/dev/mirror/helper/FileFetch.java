package dev.mirror.helper;

import dev.mirror.link.LinkMessage;
import dev.mirror.link.LinkMessages.FetchData;
import dev.mirror.link.LinkMessages.FetchEnded;
import dev.mirror.link.LinkMessages.FetchFile;
import dev.mirror.link.LinkMessages.FetchStarted;
import dev.mirror.link.LinkMessages.FileOutcome;
import java.io.IOException;
import java.io.InputStream;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.Arrays;

/** Sends one file of the phone to the Mac, on the thread that reads the files channel. */
final class FileFetch {
    private static final int CHUNK = 1 << 20;

    interface Out {
        void send(LinkMessage message) throws IOException;
    }

    private final Share share;
    private final MacPage page;
    private final Timers timers;
    private final Out out;
    private final Runnable abort;

    FileFetch(Share share, MacPage page, Timers timers, Out out, Runnable abort) {
        this.share = share;
        this.page = page;
        this.timers = timers;
        this.out = out;
        this.abort = abort;
    }

    /** Sends a file of the phone from the Mac's offset on. The hash covers all of it, so the start is read too. */
    String run(FetchFile message) throws IOException {
        SharePhone.Source source = share.files.source(message.file);
        if (source == null) {
            out.send(new FetchEnded(FileOutcome.FAILED, new byte[0], "The phone does not offer this file any more."));
            return null;
        }
        FetchEnded end;
        try (InputStream in = source.open()) {
            out.send(new FetchStarted(message.offset));
            MessageDigest digest = MessageDigest.getInstance("SHA-256");
            byte[] chunk = new byte[CHUNK];
            long at = 0;
            for (int count; (count = in.readNBytes(chunk, 0, CHUNK)) > 0; at += count) {
                digest.update(chunk, 0, count);
                int skipped = (int) Math.max(0, Math.min(count, message.offset - at));
                if (skipped == count) continue;
                // A Mac that is gone does not say so, and the write would wait for it.
                Timers.Timer limit = timers.after(FilesConnection.SILENCE_MS, abort);
                try {
                    out.send(new FetchData(Arrays.copyOfRange(chunk, skipped, count)));
                } finally {
                    limit.cancel();
                }
            }
            end = new FetchEnded(FileOutcome.DONE, digest.digest(), "");
        } catch (FilesConnection.LostConnectionException e) {
            throw e;
        } catch (IOException | RuntimeException e) {
            end = new FetchEnded(FileOutcome.FAILED, new byte[0], ControlConnection.shorten(FilesConnection.reason(e)));
        } catch (NoSuchAlgorithmException e) {
            throw new IllegalStateException(e);
        }
        out.send(end);
        SharedFile file = share.files.file(message.file);
        if (end.outcome == FileOutcome.DONE && file != null) page.moved(file, false, false);
        return null;
    }
}
