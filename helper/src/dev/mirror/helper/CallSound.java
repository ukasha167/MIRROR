package dev.mirror.helper;

import java.util.function.Consumer;

/** Calls as Android sees them, of the dialer and of apps such as WhatsApp. */
interface CallSound {
    enum State { NONE, RINGING, TALKING }

    State state();

    /** Stops the ringer, and mutes the players of apps that ring by themselves. */
    void silence();

    /** These two reach the calls of the dialer. An app may not listen. */
    void acceptRinging();

    void endCall();

    /**
     * Takes both voices from the phone's own microphone and earpiece. `heard` gets 20 ms at a time, on a
     * thread of its own. Throws when this phone or this call gives nobody the sound.
     */
    Voices open(Consumer<byte[]> heard);

    interface Voices {
        /** Never waits. What does not fit is dropped, or the voice would come later and later. */
        void say(byte[] pcm);

        /** The phone has its sound back. */
        void close();
    }
}
