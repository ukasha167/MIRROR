package dev.mirror.helper;

import dev.mirror.link.LinkMessages.AudioCodec;

/** What a child tells its session. The calls come from the child's own threads. */
interface ChildListener {
    void displayOpened(int displayId);

    /** The picture has this size from the next videoConfig on. */
    void videoSize(int width, int height);

    void videoConfig(byte[] parameterSets);

    void videoFrame(long timeUs, boolean keyFrame, byte[] data);

    /** NONE when the phone cannot capture sound. */
    void audioConfig(AudioCodec codec, byte[] setup);

    void audioPacket(long timeUs, byte[] data);

    void deviceMessage(byte[] message);

    /** The child is gone, or stopped following its protocol. The text says why. */
    void ended(String why);
}
