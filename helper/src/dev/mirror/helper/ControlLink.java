package dev.mirror.helper;

import dev.mirror.link.LinkMessage;
import dev.mirror.link.LinkMessages.ErrorCode;

/** The control connection of a session, as the session sees it. No call blocks. */
interface ControlLink {
    void send(LinkMessage message);

    /** Sends Failure, then closes the connection. */
    void fail(ErrorCode code, String detail);

    void close();
}
