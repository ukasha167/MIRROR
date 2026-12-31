package dev.mirror.helper;

import dev.mirror.link.LinkMessages.EndReason;
import dev.mirror.link.LinkMessages.PhoneForgets;
import dev.mirror.link.LinkMessages.PhoneGives;
import dev.mirror.link.LinkMessages.PhoneItem;
import dev.mirror.link.MacChannel;
import java.io.ByteArrayInputStream;
import java.net.InetAddress;
import java.net.UnknownHostException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;

/** What the phone's app hears about the Mac, and what it can do. */
public final class MacPageTest {
    private static final UUID FILE = new UUID(1, 2);

    private static final class FakeApp implements MacPage.App {
        final List<String> calls = new ArrayList<>();
        MacPage.Events events;
        boolean fails;

        @Override public void listen(MacPage.Events to) { events = to; }
        @Override public void state(String name, int reach, int sessions) {
            if (fails) throw new IllegalStateException("no app");
            calls.add(name + " " + reach + " " + sessions);
        }
        @Override public void moved(SharedFile file, boolean toPhone, boolean inDownload) {
            calls.add("moved " + file.name + " " + toPhone + " " + inDownload);
        }
    }

    private final class FakeOwner implements MacPage.Owner {
        final List<String> calls = new ArrayList<>();
        int sessions;

        @Override public int sessions() { return sessions; }
        @Override public void endSessions(EndReason reason) { calls.add("end " + reason); }
        @Override public void forget() { calls.add("forget"); }
    }

    private static final class FakeNearby implements MacPage.Nearby {
        InetAddress known;
        boolean isNear;

        @Override public void remember(InetAddress mac) { known = mac; }
        @Override public boolean isNear() { return isNear; }
    }

    private final FakeApp app = new FakeApp();
    private final FakeOwner owner = new FakeOwner();
    private final FakeNearby nearby = new FakeNearby();
    private final FakeTimers timers = new FakeTimers();
    private final FakeLink mac = new FakeLink();
    private final Share share;
    private final MacPage page;

    private MacPageTest(Path download) {
        share = new Share(null, download, Runnable::run, Runnable::run);
        page = new MacPage(app, share, nearby, Runnable::run, timers);
        page.start(owner);
    }

    private MacPageTest() {
        this(null);
    }

    private static InetAddress address() throws UnknownHostException {
        return InetAddress.getByAddress(new byte[] {10, 0, 0, 5});
    }

    public static void theAppHearsEachChangeOnce() throws Exception {
        MacPageTest test = new MacPageTest();
        test.page.connected(test.mac, address());
        test.page.named(test.mac, "Air");
        test.owner.sessions = 1;
        test.page.changed();
        test.page.changed();
        Check.equal(List.of(" 2 0", "Air 2 0", "Air 2 1"), test.app.calls);
        Check.equal(address(), test.nearby.known);
    }

    public static void aChangeOfNetworkIsNotShown() throws Exception {
        MacPageTest test = new MacPageTest();
        test.page.connected(test.mac, address());
        FakeLink next = new FakeLink();
        test.page.lost(test.mac);
        test.timers.advance(MacPage.QUIET_MS - 1);
        test.page.connected(next, address());
        test.timers.advance(MacPage.QUIET_MS);
        Check.equal(List.of(" 2 0"), test.app.calls);
        test.page.lost(next);
        test.timers.advance(MacPage.QUIET_MS);
        Check.equal(" 1 0", test.app.calls.get(1));
        Check.equal(0, test.timers.pending());
    }

    public static void aLookAsksTheNetworkAndAlwaysAnswers() {
        MacPageTest test = new MacPageTest();
        test.app.events.look();
        test.app.events.look();
        test.nearby.isNear = true;
        test.app.events.look();
        Check.equal(List.of(" 0 0", " 0 0", " 1 0"), test.app.calls);
    }

    public static void anAppThatDidNotHearItHearsItLater() throws Exception {
        MacPageTest test = new MacPageTest();
        test.app.fails = true;
        test.page.connected(test.mac, address());
        test.app.fails = false;
        test.page.changed();
        Check.equal(List.of(" 2 0"), test.app.calls);
    }

    public static void anAppThatAndroidEndedHearsTheStateAgain() throws Exception {
        MacPageTest test = new MacPageTest();
        test.page.connected(test.mac, address());
        test.app.events.appDied();
        Check.equal(List.of(" 2 0"), test.app.calls);
        test.timers.advance(MacPage.APP_RESTART_MS);
        Check.equal(List.of(" 2 0", " 2 0"), test.app.calls);
    }

    public static void anAppThatEndedIsNotStartedWithoutAMac() {
        MacPageTest test = new MacPageTest();
        test.app.events.appDied();
        test.timers.advance(MacPage.APP_RESTART_MS);
        Check.equal(List.of(), test.app.calls);
        test.nearby.isNear = true;
        test.page.appRuns();
        Check.equal(List.of(" 1 0"), test.app.calls);
    }

    public static void theUserGivesTextAndFiles() throws Exception {
        MacPageTest test = new MacPageTest();
        List<SharedFile> files = List.of(new SharedFile(FILE, "a.jpg", "image/jpeg", 3));
        test.page.connected(test.mac, address());
        Check.isTrue(!test.app.events.give("hi", files, id -> null), "a Mac that gave no name is too old");
        test.page.named(test.mac, "Air");
        Check.isTrue(test.app.events.give("hi", files, id -> () -> new ByteArrayInputStream(new byte[] {1, 2, 3})), "taken");
        Check.equal(FILE, test.mac.last(PhoneItem.class).file);
        Check.equal(1, test.mac.last(PhoneGives.class).files);
        Check.equal(3, test.share.files.source(FILE).open().readAllBytes().length);
        test.page.lost(test.mac);
        Check.isTrue(!test.app.events.give("hi", List.of(), id -> null), "nobody is there");
    }

    public static void aFileGoesAgainWhileItIsThere() throws Exception {
        Path folder = Files.createTempDirectory("page");
        MacPageTest test = new MacPageTest(folder);
        test.page.named(test.mac, "Air");
        SharedFile file = new SharedFile(FILE, "a.jpg", "image/jpeg", 3);
        Check.isTrue(!test.app.events.giveAgain(file, true), "it is not in Download");
        Files.write(folder.resolve("a.jpg"), new byte[] {1});
        Check.isTrue(test.app.events.giveAgain(file, true), "it is in Download");
        Check.isTrue(!test.app.events.giveAgain(new SharedFile(FILE, "../a.jpg", "", 3), true), "a path is no name");
        Check.isTrue(!test.app.events.giveAgain(new SharedFile(new UUID(9, 9), "a.jpg", "", 3), false), "nobody knows it");
        Files.delete(folder.resolve("a.jpg"));
        Files.delete(folder);
    }

    public static void forgettingTellsTheMacBeforeTheHelperEnds() {
        MacPageTest test = new MacPageTest();
        test.page.named(test.mac, "Air");
        test.app.events.disconnect();
        test.app.events.forget();
        Check.equal(List.of("end STOPPED_ON_PHONE", "end STOPPED_ON_PHONE", "forget"), test.owner.calls);
        Check.isTrue(test.mac.last(PhoneForgets.class) != null, "the Mac forgets too");
    }

    public static void anotherDeviceWithTheOldAddressIsNotTheMac() throws Exception {
        String[] entry = {"10.0.0.5 dev wlan0 lladdr 00:11:22:33:44:55 REACHABLE\n"};
        String[] ping = {"1 packets transmitted, 1 received, 0% packet loss"};
        NetworkNeighbour neighbour = new NetworkNeighbour(command -> command[0].endsWith("ping") ? ping[0] : entry[0]);
        Check.isTrue(!neighbour.isNear(), "no Mac is known");
        neighbour.remember(address());
        Check.isTrue(neighbour.isNear(), "it answers");
        ping[0] = "1 packets transmitted, 0 received, 100% packet loss";
        Check.isTrue(!neighbour.isNear(), "silent");
        ping[0] = "1 packets transmitted, 1 received, 0% packet loss";
        entry[0] = "10.0.0.5 dev wlan0 lladdr 66:11:22:33:44:55 REACHABLE\n";
        Check.isTrue(!neighbour.isNear(), "another device");
        Check.equal("", NetworkNeighbour.hardware("10.0.0.5 dev wlan0 FAILED"));
    }
}
