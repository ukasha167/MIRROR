package dev.mirror.helper;

import java.io.IOException;
import java.net.InetAddress;

/**
 * Finds out whether the Mac is still in the phone's network. Another device may get the Mac's old address, so its
 * hardware address has to be the same too.
 */
final class NetworkNeighbour implements MacPage.Nearby {
    interface Command {
        String run(String... command) throws IOException;
    }

    private final Command command;
    private String address = "";
    private String hardware = "";

    NetworkNeighbour(Command command) {
        this.command = command;
    }

    @Override
    public void remember(InetAddress mac) {
        address = mac.getHostAddress();
        hardware = hardware();
    }

    @Override
    public boolean isNear() {
        if (address.isEmpty() || hardware.isEmpty()) return false;
        try {
            // One packet, and one second for its answer.
            String answer = command.run("/system/bin/ping", "-n", "-c", "1", "-W", "1", address);
            return answer.contains("1 received") && hardware().equals(hardware);
        } catch (IOException e) {
            Trace.log("No look for the Mac", e);
            return false;
        }
    }

    private String hardware() {
        try {
            int zone = address.indexOf('%');
            return hardware(command.run("/system/bin/ip", "neigh", "show", "to", zone < 0 ? address : address.substring(0, zone)));
        } catch (IOException e) {
            Trace.log("The Mac's neighbour entry cannot be read", e);
            return "";
        }
    }

    /** "192.168.1.5 dev wlan0 lladdr 00:11:22:33:44:55 REACHABLE". Empty without an entry. */
    static String hardware(String neighbours) {
        String[] words = neighbours.trim().split("\\s+");
        for (int i = 0; i + 1 < words.length; i++) if (words[i].equals("lladdr")) return words[i + 1];
        return "";
    }
}
