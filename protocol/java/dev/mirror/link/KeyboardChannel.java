package dev.mirror.link;

import dev.mirror.link.LinkMessages.Channel;
import dev.mirror.link.LinkMessages.Side;
import java.io.ByteArrayInputStream;
import java.io.IOException;

/**
 * How the helper and Mirror Keyboard, which is part of the Android app, talk on the phone.
 *
 * The helper calls METHOD of the app's provider with a binder of its own under BINDER and gets the keyboard's
 * binder back under the same name. Each side sees when the other one dies. Every call is one way, so the calls
 * to one binder arrive in order. After the interface's name a call holds:
 *
 * <pre>
 * To the keyboard
 * MESSAGE  byte[]        a frame of the link: EditText or PressKey
 * LEAVE    nothing       the keyboard selects the one before it
 *
 * To the helper
 * MESSAGE  int, byte[]   the display of the text field, and a frame: TextField or TextCaret
 * LEFT     nothing       the keyboard has selected another one
 * </pre>
 */
public final class KeyboardChannel {
    public static final String AUTHORITY = "dev.mirror.companion.keyboard";
    public static final String METHOD = "connect";
    public static final String BINDER = "binder";
    public static final String INTERFACE = "dev.mirror.keyboard";
    public static final int MESSAGE = 1;
    public static final int LEAVE = 2;
    public static final int LEFT = 2;

    private KeyboardChannel() {}

    /** The one message in a frame that sender made. */
    public static LinkMessage read(byte[] frame, Side sender) throws IOException {
        if (frame == null) throw new IOException("A keyboard message has no frame.");
        FrameReader reader = new FrameReader(new ByteArrayInputStream(frame), sender);
        reader.open(Channel.CONTROL);
        LinkMessage message = reader.next();
        if (message == null) throw new IOException("A keyboard message is empty. Expected one frame.");
        return message;
    }
}
