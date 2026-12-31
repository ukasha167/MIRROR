package dev.mirror.helper;

import dev.mirror.link.LinkMessage;
import dev.mirror.link.LinkMessages.PhoneItem;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.function.Function;

/** The files of the phone that the Mac knows by an id, with a way to read each one. */
final class PhoneFiles {
    private static final class Held {
        final SharedFile file;
        final SharePhone.Source source;

        Held(SharedFile file, SharePhone.Source source) {
            this.file = file;
            this.source = source;
        }
    }

    private final Path download;
    private final Map<UUID, Held> held = Share.limited();

    /** download is null in most tests. */
    PhoneFiles(Path download) {
        this.download = download;
    }

    /** Null for an id that nobody knows. */
    synchronized SharePhone.Source source(UUID id) {
        Held found = held.get(id);
        return found == null ? null : found.source;
    }

    /** Null for an id that nobody knows. */
    synchronized SharedFile file(UUID id) {
        Held found = held.get(id);
        return found == null ? null : found.file;
    }

    synchronized void keep(SharedFile file, SharePhone.Source source) {
        held.put(file.id, new Held(file, source));
    }

    /** Keeps the files, and names them for the Mac. */
    List<LinkMessage> name(List<SharedFile> files, Function<UUID, SharePhone.Source> open) {
        List<LinkMessage> messages = new ArrayList<>();
        for (SharedFile file : files.subList(0, Math.min(files.size(), Share.MOST_FILES))) {
            keep(file, open.apply(file.id));
            messages.add(new PhoneItem(file.id, Share.shorten(file.name), Share.shorten(file.mime), file.size));
        }
        return messages;
    }

    /** A file that moved before. Null when it is not there any more. */
    SharePhone.Source again(SharedFile file, boolean inDownload) {
        if (!inDownload) return source(file.id);
        if (download == null || Share.notAName(file.name) != null) return null;
        Path path = download.resolve(file.name);
        return Files.isRegularFile(path) ? () -> Files.newInputStream(path) : null;
    }
}
