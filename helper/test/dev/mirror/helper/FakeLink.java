package dev.mirror.helper;

import dev.mirror.link.LinkMessage;
import dev.mirror.link.LinkMessages.ErrorCode;
import java.util.ArrayList;
import java.util.List;

/** A control connection that remembers what the session did with it. */
final class FakeLink implements ControlLink {
    final List<LinkMessage> sent = new ArrayList<>();
    ErrorCode failure;
    boolean closed;

    @Override
    public void send(LinkMessage message) {
        sent.add(message);
    }

    @Override
    public void fail(ErrorCode code, String detail) {
        failure = code;
        closed = true;
    }

    @Override
    public void close() {
        closed = true;
    }

    /** The last message of this kind, or null. */
    <T extends LinkMessage> T last(Class<T> kind) {
        T found = null;
        for (LinkMessage message : sent) if (kind.isInstance(message)) found = kind.cast(message);
        return found;
    }
}
