package dev.mirror.helper;

import java.net.Inet6Address;
import java.net.InetAddress;
import java.net.NetworkInterface;
import java.net.SocketException;
import java.util.regex.Pattern;

/**
 * Decides whether a connection may go on, by the phone's own address it arrived at.
 *
 * The helper listens on every interface, so that Wi-Fi, the phone's hotspot and USB tethering
 * work without a restart when they change. Mobile data and VPNs lead to strangers, and so does
 * a public address on any interface.
 */
final class LocalAddressRule {
    /** Mobile data: Qualcomm, Samsung and Google, MediaTek, older ones, and IPv4 over IPv6. */
    private static final Pattern MOBILE =
        Pattern.compile("(r_|rev_)?rmnet.*|ccmni.*|cc\\d?mni.*|pdp.*|ppp.*|wwan.*|umts.*|seth_.*|qmi.*|clat.*|v4-.*");
    private static final Pattern VPN =
        Pattern.compile("tun.*|tap.*|wg.*|ipsec.*|xfrm.*|gre.*|sit.*|ip_vti.*|ip6.*");

    private LocalAddressRule() {}

    /** Null when the connection is allowed, otherwise the reason. */
    static String refusal(InetAddress local) {
        if (local.isLoopbackAddress()) return null;
        try {
            NetworkInterface found = NetworkInterface.getByInetAddress(local);
            if (found == null) return "no interface has the address it arrived at";
            return refusal(found.getName(), found.isPointToPoint(), local);
        } catch (SocketException e) {
            return "the interface list could not be read: " + e.getMessage();
        }
    }

    /** The address whose handshakes count together. The phone's programs have many, and share one. */
    static InetAddress origin(InetAddress remote) {
        try {
            boolean own = remote.isLoopbackAddress() || NetworkInterface.getByInetAddress(remote) != null;
            return own ? InetAddress.getLoopbackAddress() : remote;
        } catch (SocketException e) {
            return remote;
        }
    }

    static String refusal(String name, boolean pointToPoint, InetAddress local) {
        if (local.isLoopbackAddress()) return null;
        if (MOBILE.matcher(name).matches()) return "it arrived over mobile data (" + name + ")";
        if (VPN.matcher(name).matches()) return "it arrived over a VPN (" + name + ")";
        // Wi-Fi, a hotspot and USB tethering are never point to point. Mobile data and VPNs are.
        if (pointToPoint) return "it arrived over a point-to-point link (" + name + ")";
        if (!isPrivate(local)) return "it arrived at a public address (" + name + ")";
        return null;
    }

    /** Private, link-local and carrier-shared ranges: addresses the internet cannot reach. */
    static boolean isPrivate(InetAddress address) {
        if (address.isLoopbackAddress() || address.isLinkLocalAddress()) return true;
        byte[] bytes = address.getAddress();
        if (address instanceof Inet6Address) return (bytes[0] & 0xfe) == 0xfc; // fc00::/7
        if (address.isSiteLocalAddress()) return true; // 10/8, 172.16/12, 192.168/16
        return (bytes[0] & 0xff) == 100 && (bytes[1] & 0xc0) == 64; // 100.64/10
    }
}
