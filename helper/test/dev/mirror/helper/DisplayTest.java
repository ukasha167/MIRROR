package dev.mirror.helper;

import dev.mirror.link.LinkMessage;
import dev.mirror.link.LinkMessages.Channel;
import dev.mirror.link.LinkMessages.ErrorCode;
import dev.mirror.link.LinkMessages.Failure;
import dev.mirror.link.LinkMessages.GetTaskPicture;
import dev.mirror.link.LinkMessages.Hello;
import dev.mirror.link.LinkMessages.ListTasks;
import dev.mirror.link.LinkMessages.OpenHome;
import dev.mirror.link.LinkMessages.PhoneScreen;
import dev.mirror.link.LinkMessages.Ping;
import dev.mirror.link.LinkMessages.Pong;
import dev.mirror.link.LinkMessages.ResizeDisplay;
import dev.mirror.link.LinkMessages.SessionOpened;
import dev.mirror.link.LinkMessages.TouchPair;
import dev.mirror.link.LinkMessages.TouchpadAction;
import dev.mirror.link.LinkMessages.TouchpadScroll;
import dev.mirror.link.LinkMessages.Welcome;
import dev.mirror.link.LinkMessages;
import java.util.List;

/** The size of the phone's own screen, and a new size for a session's display. */
public final class DisplayTest {
    private static void open(ConnectionTest test, TestMac.Link control) throws Exception {
        control.send(Samples.open(Samples.ID));
        ConnectionTest.until("a child starts", () -> !test.starter.children.isEmpty());
        test.starter.last().open(57);
        control.next(SessionOpened.class);
    }

    public static void aNewSizeGoesToTheChildWithItsDensity() throws Exception {
        ConnectionTest.withHelper(test -> {
            TestMac.Link control = test.mac.control();
            open(test, control);
            control.send(new ResizeDisplay(674, 1462, 262));
            control.send(new Ping(1, 1));
            control.next(Pong.class);
            Check.equal(ControlMessages.resizeDisplay(674, 1462, 262), test.starter.last().last(123));
        });
    }

    public static void aTouchpadScrollGoesToTheChild() throws Exception {
        ConnectionTest.withHelper(test -> {
            TestMac.Link control = test.mac.control();
            open(test, control);
            // 1.5 pixels to the left and 2 down.
            control.send(new TouchpadScroll(TouchpadAction.MOVE, 260, 1026, 1080, 2340, 0xffff_fe80L, 512, 0x0102_0304L));
            control.send(new Ping(1, 1));
            control.next(Pong.class);
            Check.equal(new byte[] {121, 2, 0, 0, 1, 4, 0, 0, 4, 2, 4, 0x38, 9, 0x24, (byte) 0xbf, (byte) 0xc0, 0, 0,
                0x40, 0, 0, 0, 0, 0, 0, 0, 1, 2, 3, 4}, test.starter.last().last(121));
        });
    }

    public static void twoFingersGoToTheChildTogether() throws Exception {
        ConnectionTest.withHelper(test -> {
            TestMac.Link control = test.mac.control();
            open(test, control);
            control.send(new TouchPair(TouchpadAction.BEGIN, 1, 2, 3, 4, 1080, 2340, 5));
            control.send(new Ping(1, 1));
            control.next(Pong.class);
            Check.equal(new byte[] {120, 0, 0, 0, 0, 1, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 4, 4, 0x38, 9, 0x24, 0, 0, 0, 0, 0, 0, 0, 5},
                test.starter.last().last(120));
        });
    }

    public static void onlyTheBeginOfAScrollShowsUse() {
        for (TouchpadAction action : TouchpadAction.values()) {
            byte[] message = ControlMessages.touchpadScroll(new TouchpadScroll(action, 1, 1, 10, 10, 0, 0, 0));
            Check.equal(action == TouchpadAction.BEGIN, ControlMessages.showsUse(message));
        }
    }

    public static void aSizeOutsideTheLimitsIsRefused() throws Exception {
        for (ResizeDisplay bad : new ResizeDisplay[] {new ResizeDisplay(63, 1000, 240), new ResizeDisplay(1000, 8193, 240),
                new ResizeDisplay(1000, 1000, 0), new ResizeDisplay(1000, 1000, 1001)}) {
            ConnectionTest.withHelper(test -> {
                TestMac.Link control = test.mac.control();
                open(test, control);
                control.send(bad);
                Failure failure = control.next(Failure.class);
                Check.equal(ErrorCode.MALFORMED_MESSAGE, failure.code);
                Check.isTrue(failure.detail.startsWith("ResizeDisplay has "), failure.detail);
                Check.equal(0, test.starter.last().count(123));
            });
        }
    }

    public static void whatIsAboutADisplayNeedsASession() throws Exception {
        for (LinkMessage message : List.of(new OpenHome(), new ListTasks(1), new GetTaskPicture(1, 11), new ResizeDisplay(674, 1462, 262),
                new TouchpadScroll(TouchpadAction.BEGIN, 1, 1, 10, 10, 0, 0, 0), new TouchPair(TouchpadAction.BEGIN, 1, 1, 2, 2, 10, 10, 0))) {
            ConnectionTest.withHelper(test -> {
                TestMac.Link control = test.mac.control();
                control.send(message);
                Check.equal(ErrorCode.UNEXPECTED_MESSAGE, control.next(Failure.class).code);
                Check.equal(0, test.home.displays().size());
            });
        }
    }

    public static void theMacHearsTheSizeOfThePhonesScreenFirst() throws Exception {
        ConnectionTest.withHelper(test -> {
            test.screen = () -> new PhoneScreen(1080, 2340, 420);
            LinkMessage first = test.mac.control().reader.next();
            Check.isTrue(first instanceof PhoneScreen, "" + first);
            PhoneScreen screen = (PhoneScreen) first;
            Check.equal("1080 2340 420", screen.width + " " + screen.height + " " + screen.dpi);
        });
    }

    public static void anOlderMacAndAnUnknownSizeGetNoMessage() throws Exception {
        for (int minor : new int[] {LinkMessages.Type.PHONE_SCREEN.since - 1, LinkMessages.MINOR}) {
            ConnectionTest.withHelper(test -> {
                test.screen = () -> minor == LinkMessages.MINOR ? null : new PhoneScreen(1080, 2340, 420);
                TestMac.Link control = test.mac.secure();
                control.send(new Hello(LinkMessages.MAJOR, minor, Channel.CONTROL, TestMac.NONE, "test"));
                control.next(Welcome.class);
                control.reader.open(Channel.CONTROL);
                control.send(new Ping(3, 1));
                LinkMessage first = control.reader.next();
                Check.isTrue(first instanceof Pong, "" + first);
            });
        }
    }

    public static void aPhoneOnItsSideIsMeasuredUpright() {
        for (int rotation = 0; rotation < 4; rotation++) {
            boolean turned = rotation % 2 == 1;
            PhoneScreen screen = OwnScreen.upright(turned ? 2340 : 1080, turned ? 1080 : 2340, rotation, 420);
            Check.equal("1080 2340", screen.width + " " + screen.height);
        }
    }
}
