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

    public static void handshakePlaces() throws Exception {
        HandshakeGate gate = new HandshakeGate();
        InetAddress stranger = InetAddress.getByName("192.168.1.66");
        InetAddress mac = InetAddress.getByName("192.168.1.2");
        for (int i = 0; i < HandshakeGate.LIMIT_PER_ADDRESS; i++) Check.isTrue(gate.enter(stranger), "place " + i);
        Check.isTrue(!gate.enter(stranger), "one address has a limit");
        Check.isTrue(gate.enter(mac), "the Mac still gets in");
        Check.isTrue(gate.enter(mac), "twice");
        Check.isTrue(!gate.enter(InetAddress.getByName("192.168.1.3")), "8 in all");
        gate.leave(stranger);
        Check.isTrue(gate.enter(mac), "a place came free");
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
