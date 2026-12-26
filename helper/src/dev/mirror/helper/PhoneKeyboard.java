package dev.mirror.helper;

import dev.mirror.link.LinkMessage;

/** Android's choice of keyboard, and the way to Mirror Keyboard. Every call may block, except those of Line. */
interface PhoneKeyboard {
    String MIRROR = "dev.mirror.companion/.keyboard.MirrorKeyboard";

    /** The id of the keyboard that is selected, "" for none. */
    String selected();

    /** Puts Mirror Keyboard in Android's list of keyboards. Throws when the phone has none. */
    void enable();

    void disable();

    void select(String id);

    /** Throws when the app does not answer. */
    Line connect(Events events);

    /** Leads to Mirror Keyboard. Calls return at once and arrive in order. */
    interface Line {
        void send(LinkMessage message);

        /** The keyboard selects the one that was there before it. */
        void leave();

        void close();
    }

    /** Calls come on any thread. */
    interface Events {
        /** TextField or TextCaret, for a text field on this display. */
        void message(int displayId, LinkMessage message);

        /** Mirror Keyboard has selected another one by itself. */
        void left();

        /** The app is gone. */
        void died();
    }
}
