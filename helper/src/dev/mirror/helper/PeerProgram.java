package dev.mirror.helper;

import java.io.IOException;
import java.net.InetAddress;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.util.List;

/**
 * Tells whether an app on this phone opened a connection. The Mac's, over USB, come from adbd, and
 * that is no app.
 *
 * <pre>
 * /proc/net/tcp and tcp6, one line for each socket, fields separated by spaces:
 *
 * Field  Holds
 * 0      number of the line, "12:"
 * 1      own address ":" own port, in hex
 * 2      the other side's address ":" port, in hex
 * 3      state, 01 while both sides are open
 * 4 - 6  queues and timers
 * 7      user id, decimal. Of a closed socket it is 0, whoever had it.
 *
 * An address is 1 or 4 words of 32 bits, each printed as a number in the phone's byte order, which
 * is little-endian: 127.0.0.1 is 0100007F. A port is 4 digits: 47113 is B809. In tcp6, an IPv4
 * address has 0000000000000000FFFF0000 in front.
 * </pre>
 */
final class PeerProgram {
    private static final String[] TABLES = {"/proc/net/tcp", "/proc/net/tcp6"};
    private static final String IPV4_IN_IPV6 = "0000000000000000FFFF0000";

    private PeerProgram() {}

    /** False when the phone hides its tables: that must not lock the Mac out. */
    static boolean isApp(Socket accepted) {
        try {
            boolean readable = false;
            for (String table : TABLES) {
                Path path = Paths.get(table);
                if (!Files.isReadable(path)) continue;
                readable = true;
                int user = user(Files.readAllLines(path, StandardCharsets.US_ASCII), accepted.getInetAddress(),
                    accepted.getPort(), accepted.getLocalAddress(), accepted.getLocalPort());
                if (user >= 0) return isApp(user);
            }
            // The other side has closed its socket already. An app may do that all the time, the Mac does not.
            return readable;
        } catch (IOException | RuntimeException e) {
            Trace.log("Could not tell who opened a connection", e);
            return false;
        }
    }

    /** Android numbers the users of apps from 10000, and starts again every 100000 for each person. */
    static boolean isApp(int user) {
        return user % 100_000 >= 10_000;
    }

    /** The user id of the open socket with these two ends, or -1. */
    static int user(List<String> table, InetAddress from, int fromPort, InetAddress to, int toPort) {
        String own = end(from, fromPort);
        String other = end(to, toPort);
        for (String line : table) {
            String[] fields = line.trim().split("\\s+");
            if (fields.length < 8 || !fields[3].equals("01") || !matches(fields[1], own) || !matches(fields[2], other)) continue;
            return Integer.parseInt(fields[7]);
        }
        return -1;
    }

    private static boolean matches(String field, String end) {
        return field.equals(end) || field.equals(IPV4_IN_IPV6 + end);
    }

    private static String end(InetAddress address, int port) {
        byte[] bytes = address.getAddress();
        StringBuilder text = new StringBuilder();
        for (int word = 0; word < bytes.length; word += 4) {
            for (int i = 3; i >= 0; i--) text.append(String.format("%02X", bytes[word + i] & 0xff));
        }
        return text.append(String.format(":%04X", port)).toString();
    }
}
