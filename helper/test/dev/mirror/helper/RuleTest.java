package dev.mirror.helper;

import java.net.InetAddress;

/** Addresses, package names, handshake places and request values. */
public final class RuleTest {
    private static boolean allowed(String name, boolean pointToPoint, String address) throws Exception {
        return LocalAddressRule.refusal(name, pointToPoint, InetAddress.getByName(address)) == null;
    }

    public static void localNetworksAreAllowed() throws Exception {
        Check.isTrue(allowed("lo", false, "127.0.0.1"), "adb forward");
        Check.isTrue(allowed("lo", false, "::1"), "adb forward, IPv6");
        Check.isTrue(allowed("wlan0", false, "192.168.1.20"), "Wi-Fi");
        Check.isTrue(allowed("wlan0", false, "10.0.0.7"), "Wi-Fi 10/8");
        Check.isTrue(allowed("wlan0", false, "fe80::1"), "Wi-Fi link-local");
        Check.isTrue(allowed("wlan0", false, "fd12::1"), "Wi-Fi unique local");
        Check.isTrue(allowed("wlan2", false, "172.20.3.1"), "hotspot");
        Check.isTrue(allowed("swlan0", false, "192.168.43.1"), "hotspot, Samsung");
        Check.isTrue(allowed("ncm0", false, "192.168.7.1"), "USB tethering");
        Check.isTrue(allowed("rndis0", false, "192.168.42.129"), "USB tethering, older phones");
    }

    public static void mobileDataAndVpnAreRefused() throws Exception {
        for (String name : new String[] {"rmnet1", "rmnet_data0", "r_rmnet_data0", "ccmni1", "pdp_ip0", "v4-rmnet1", "tun0", "wg0", "ipsec1", "ppp0"}) {
            Check.isTrue(!allowed(name, false, "10.1.2.3"), name);
        }
        Check.isTrue(!allowed("odd0", true, "10.1.2.3"), "point to point");
    }

    public static void publicAddressesAreRefused() throws Exception {
        Check.isTrue(!allowed("wlan0", false, "8.8.8.8"), "IPv4");
        Check.isTrue(!allowed("wlan0", false, "2001:db8::1"), "IPv6");
        Check.isTrue(!allowed("wlan0", false, "172.32.0.1"), "just outside 172.16/12");
        Check.isTrue(!allowed("wlan0", false, "100.128.0.1"), "just outside 100.64/10");
    }

    public static void anAddressOfNoInterfaceIsRefused() throws Exception {
        Check.isTrue(LocalAddressRule.refusal(InetAddress.getByName("192.0.2.1")) != null, "TEST-NET-1");
    }

    public static void packageNames() {
        for (String good : new String[] {"com.google.android.calculator", "a.b", "com.Foo_1.bar2"}) {
            Check.isTrue(PackageName.isValid(good), good);
        }
        for (String bad : new String[] {"", "calculator", "com.", ".com.a", "com..a", "com.1a", "com.a b", "com.a;reboot",
                "+com.a.b", "?calc", "com.a\n", "com.a/.Main", "com.\u0430.b", "a." + "b".repeat(300)}) {
            Check.isTrue(!PackageName.isValid(bad), bad);
        }
    }

    /** Enters the gate and remembers who was ended. */
    private static final class Guests {
        final HandshakeGate gate = new HandshakeGate();
        final StringBuilder ended = new StringBuilder();

        HandshakeGate.Guest enter(String name, String address) throws Exception {
            HandshakeGate.Guest guest = () -> ended.append(name).append(' ');
            Check.isTrue(gate.enter(InetAddress.getByName(address), guest), name + " gets in");
            return guest;
        }
    }

    public static void aStrangerCannotKeepTheMacOut() throws Exception {
        Guests guests = new Guests();
        for (int i = 0; i < 6; i++) guests.enter("s" + i, "192.168.1.66");
        guests.enter("m1", "192.168.1.2");
        guests.enter("m2", "192.168.1.2");
        Check.equal("", guests.ended.toString());
        guests.enter("s6", "192.168.1.66");
        guests.enter("m3", "192.168.1.2");
        guests.enter("m4", "192.168.1.2");
        Check.equal("s0 s1 s2 ", guests.ended.toString());
        // It holds 4 of 8 now, as many as the Mac, and began first.
        guests.enter("s7", "192.168.1.66");
        guests.enter("s8", "192.168.1.66");
        Check.equal("s0 s1 s2 s3 s4 ", guests.ended.toString());
    }

    public static void aPlaceIsGivenBackOnce() throws Exception {
        Guests guests = new Guests();
        HandshakeGate.Guest first = guests.enter("a", "10.0.0.1");
        for (int i = 0; i < 6; i++) guests.enter("b" + i, "10.0.0.1");
        Check.equal("a ", guests.ended.toString());
        guests.gate.leave(first);
        Check.fails("without enter", () -> guests.gate.leave(first));
        Check.isTrue(guests.gate.isFull(InetAddress.getByName("10.0.0.1")), "6 places for one address");
        Check.isTrue(!guests.gate.isFull(InetAddress.getByName("10.0.0.2")), "room for another");
    }

    public static void endedHandshakesThatDoNotLeaveAreLimited() throws Exception {
        Guests guests = new Guests();
        HandshakeGate.Guest first = guests.enter("first", "10.0.0.1");
        for (int i = 0; i < HandshakeGate.LIMIT_PER_ADDRESS + HandshakeGate.LIMIT - 1; i++) guests.enter("s", "10.0.0.1");
        InetAddress mac = InetAddress.getByName("10.0.0.1");
        Check.isTrue(!guests.gate.enter(mac, () -> {}), "8 have not left");
        guests.gate.leave(first);
        Check.isTrue(guests.gate.enter(mac, () -> {}), "one left");
    }

    public static void thePhonesOwnAddressesCountAsOne() throws Exception {
        InetAddress loopback = InetAddress.getLoopbackAddress();
        Check.equal(loopback, LocalAddressRule.origin(InetAddress.getByName("127.0.0.2")));
        Check.equal(loopback, LocalAddressRule.origin(InetAddress.getByName("::1")));
        for (java.net.InterfaceAddress own : java.util.Collections.list(java.net.NetworkInterface.getNetworkInterfaces())
                .stream().flatMap(each -> each.getInterfaceAddresses().stream()).toArray(java.net.InterfaceAddress[]::new)) {
            Check.equal(loopback, LocalAddressRule.origin(own.getAddress()));
        }
        InetAddress other = InetAddress.getByName("192.0.2.1");
        Check.equal(other, LocalAddressRule.origin(other));
    }

    public static void theUserOfAConnection() throws Exception {
        java.util.List<String> table = java.util.Arrays.asList(
            "  sl  local_address rem_address   st tx_queue rx_queue tr tm->when retrnsmt   uid  timeout inode",
            "   0: 0100007F:B809 00000000:0000 0A 00000000:00000000 00:00000000 00000000  2000        0 1 1 0",
            "   1: 0200007F:D431 0100007F:B809 01 00000000:00000000 00:00000000 00000000 10325        0 2 1 0",
            "   2: 0100007F:D431 0100007F:B809 01 00000000:00000000 00:00000000 00000000  2000        0 3 1 0",
            "   3: 0100007F:D432 0100007F:B809 05 00000000:00000000 00:00000000 00000000     0        0 0 1 0",
            "   4: 0000000000000000FFFF00000100007F:D433 0000000000000000FFFF00000100007F:B809 01 0:0 0:0 0 1010325 0 4",
            "   5: 000080FE000000000000000001000000:D434 000080FE000000000000000002000000:B809 01 0:0 0:0 0 10001 0 5");
        InetAddress one = InetAddress.getByName("127.0.0.1");
        Check.equal(2000, PeerProgram.user(table, one, 0xd431, one, 47113));
        Check.equal(10325, PeerProgram.user(table, InetAddress.getByName("127.0.0.2"), 0xd431, one, 47113));
        Check.equal(-1, PeerProgram.user(table, one, 0xd432, one, 47113));
        Check.equal(1010325, PeerProgram.user(table, one, 0xd433, one, 47113));
        Check.equal(10001, PeerProgram.user(table, InetAddress.getByName("fe80::1"), 0xd434, InetAddress.getByName("fe80::2"), 47113));
        Check.isTrue(PeerProgram.isApp(10325) && PeerProgram.isApp(1010325), "apps");
        Check.isTrue(!PeerProgram.isApp(2000) && !PeerProgram.isApp(0), "adbd");
    }

    public static void anErrorEndsOnlyItsThread() throws Exception {
        Thread.UncaughtExceptionHandler before = Thread.getDefaultUncaughtExceptionHandler();
        boolean[] reached = new boolean[1];
        Thread.setDefaultUncaughtExceptionHandler((thread, error) -> reached[0] = true);
        try {
            Threads.start("test", () -> {
                throw new IllegalStateException("test");
            }).join();
        } finally {
            Thread.setDefaultUncaughtExceptionHandler(before);
        }
        Check.isTrue(!reached[0], "Android ends the process in this handler");
    }

    public static void requestValues() {
        Check.fails("width", () -> SessionRequest.of(Samples.open(Samples.ID, 0, 800, "")));
        Check.fails("height", () -> SessionRequest.of(Samples.open(Samples.ID, 800, 9000, "")));
        Check.fails("startApp", () -> SessionRequest.of(Samples.open(Samples.ID, 800, 800, "x; reboot")));
        Check.fails("zeros", () -> SessionRequest.of(Samples.open(new java.util.UUID(0, 0), 800, 800, "")));
        Check.equal(2_000_000, SessionRequest.clampBitRate(1));
        Check.equal(24_000_000, SessionRequest.clampBitRate(0xffffffffL));
    }
}
