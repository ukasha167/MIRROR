package dev.mirror.link;

import java.io.IOException;

/** Why a frame was refused. The text says what arrived and what was expected. */
public final class LinkException extends IOException {
    private static final long serialVersionUID = 1;

    public enum Kind {
        UNKNOWN_TYPE,
        WRONG_SIDE,
        WRONG_CHANNEL,
        PAYLOAD_TOO_LARGE,
        PAYLOAD_TOO_SHORT,
        BAD_BOOL,
        UNKNOWN_VALUE,
        INVALID_UTF8,
        CLOSED_INSIDE_FRAME,
        /** Only when writing: a value does not fit its field. */
        OUT_OF_RANGE
    }

    public final Kind kind;

    LinkException(Kind kind, String text) {
        super(text);
        this.kind = kind;
    }
}
