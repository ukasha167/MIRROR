package dev.mirror.helper;

import java.util.UUID;

/** A file that one side offers to the other. Nothing of it moves before somebody wants it. */
final class SharedFile {
    static final long UNKNOWN_SIZE = -1;

    final UUID id;
    final String name;
    final String mime;
    final long size;

    SharedFile(UUID id, String name, String mime, long size) {
        this.id = id;
        this.name = name;
        this.mime = mime;
        this.size = size;
    }
}
