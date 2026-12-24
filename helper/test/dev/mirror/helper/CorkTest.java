package dev.mirror.helper;

import dev.mirror.link.LinkMessages.Channel;
import dev.mirror.link.LinkMessages.SessionOpened;
import dev.mirror.link.LinkMessages.VideoConfig;
import dev.mirror.link.LinkMessages.VideoFrame;

/** The cork on a real connection. That Android obeys it shows only on a phone. */
public final class CorkTest {
    private CorkTest() {}

    public static void aVideoFrameLeavesInOnePiece() throws Exception {
        ConnectionTest.withHelper(test -> {
            TestMac.Link control = test.mac.control();
            control.send(Samples.open(Samples.ID));
            ConnectionTest.until("a child starts", () -> !test.starter.children.isEmpty());
            FakeChild child = test.starter.last();
            child.open(57);
            control.next(SessionOpened.class);
            TestMac.Link video = test.mac.open(Channel.VIDEO, Samples.ID);
            video.next(VideoConfig.class);
            video.next(VideoFrame.class);
            child.events.videoFrame(20, false, new byte[40_000]);
            video.next(VideoFrame.class);

            Check.equal(1, test.corks.made.size()); // only the picture has large messages
            FakeCork cork = test.corks.made.get(0);
            ConnectionTest.until("on and off for each of 3 messages", () -> cork.steps().equals("+-+-+-"));
            video.close();
            ConnectionTest.until("closed with the connection", () -> cork.steps().endsWith("x"));
        });
    }
}
