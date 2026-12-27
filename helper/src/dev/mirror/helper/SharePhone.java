package dev.mirror.helper;

import dev.mirror.link.LinkMessages.DragStep;
import java.io.IOException;
import java.io.InputStream;
import java.nio.file.Path;
import java.util.List;
import java.util.UUID;
import java.util.function.Consumer;

/** Drags, the clipboard, recent files and the progress notice on the phone. Every call may block and may throw a RuntimeException. */
interface SharePhone {
    /** Takes news from the app. Call it once, first. */
    void listen(Events events);

    /** Puts the app's small window into the corner of a new display, where drags start and end. */
    void openCorner(int display);

    void closeCorner(int display);

    void prepareDrag(int display, int drag, List<SharedFile> files);

    /** Empty strings for what there is not. */
    void setClipboard(String text, String html, List<SharedFile> files);

    /** Tells on any thread what somebody copied on the phone, never what the Mac sent or an app marked as secret. The result ends it. */
    Runnable watchClipboard(Consumer<Clip> copied);

    /** The newest photos, videos, screenshots and downloads. */
    List<Recent> recents(int most) throws IOException;

    /** A small JPEG, empty when there is none. */
    byte[] thumbnail(Recent file);

    /** Opens a file on the display in the app that shows such files, or offers it to the apps that take them. */
    void show(int display, SharedFile file, boolean shares);

    /** Opens the Download folder on the display. */
    void showDownloads(int display);

    void showProgress(String title, boolean toPhone, long done, long total);

    interface Source {
        InputStream open() throws IOException;
    }

    interface Events {
        void dragStep(int drag, DragStep step);

        void phoneDrag(int display, boolean active);

        /** files come with a way to read them. */
        void dragTaken(int display, String text, List<SharedFile> files, java.util.function.Function<UUID, Source> sources);

        /** Waits until the Mac has sent the file. */
        Path want(UUID file) throws IOException;
    }

    final class Clip {
        final String text;
        final String html;
        final List<SharedFile> files;
        final java.util.function.Function<UUID, Source> sources;

        Clip(String text, String html, List<SharedFile> files, java.util.function.Function<UUID, Source> sources) {
            this.text = text;
            this.html = html;
            this.files = files;
            this.sources = sources;
        }
    }

    final class Recent {
        final Path path;
        final String mime;
        final long size;
        final long modifiedMs;

        Recent(Path path, String mime, long size, long modifiedMs) {
            this.path = path;
            this.mime = mime;
            this.size = size;
            this.modifiedMs = modifiedMs;
        }
    }
}
