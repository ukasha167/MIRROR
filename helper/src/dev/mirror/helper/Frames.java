package dev.mirror.helper;

import dev.mirror.link.LinkException;
import dev.mirror.link.LinkMessage;

/** Turns messages into bytes for a queue. */
final class Frames {
    private Frames() {}

    static byte[] of(LinkMessage message) {
        try {
            return message.frame();
        } catch (LinkException e) {
            // The readers of the child's sockets checked every size and range.
            throw new IllegalStateException(e);
        }
    }
}
