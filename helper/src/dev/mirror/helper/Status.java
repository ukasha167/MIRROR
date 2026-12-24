package dev.mirror.helper;

import java.io.IOException;

/**
 * What a running helper tells about itself.
 *
 * <pre>
 * One line of ASCII on the management socket, fields separated by one space:
 *
 * build  SHA-256 of the Mac's certificate  port  pid  sessions  phone's certificate in base64
 * </pre>
 */
final class Status {
    final String build;
    final String macHash;
    final int port;
    final int pid;
    final int sessions;
    final String certificate;

    Status(String build, String macHash, int port, int pid, int sessions, String certificate) {
        this.build = build;
        this.macHash = macHash;
        this.port = port;
        this.pid = pid;
        this.sessions = sessions;
        this.certificate = certificate;
    }

    String line() {
        return String.join(" ", build, macHash, Integer.toString(port), Integer.toString(pid),
            Integer.toString(sessions), certificate);
    }

    static Status parse(String line) throws IOException {
        String[] fields = line.split(" ");
        if (fields.length != 6) {
            throw new IOException("The running helper answered with " + fields.length + " fields. Expected 6.");
        }
        try {
            return new Status(fields[0], fields[1], Integer.parseInt(fields[2]), Integer.parseInt(fields[3]),
                Integer.parseInt(fields[4]), fields[5]);
        } catch (NumberFormatException e) {
            throw new IOException("The running helper answered with a field that is not a number: " + e.getMessage());
        }
    }

    boolean matches(String wantedBuild, String wantedMacHash) {
        return build.equals(wantedBuild) && macHash.equals(wantedMacHash);
    }

    /** The JSON of helper/README.md, open at the end for more fields. */
    String json() {
        return "{\"running\":true,\"version\":" + quote(build) + ",\"port\":" + port + ",\"pid\":" + pid
            + ",\"certificate\":" + quote(certificate) + ",\"sessions\":" + sessions;
    }

    static String quote(String text) {
        StringBuilder out = new StringBuilder("\"");
        for (int i = 0; i < text.length(); i++) {
            char c = text.charAt(i);
            if (c == '"' || c == '\\') out.append('\\').append(c);
            else if (c < 0x20) out.append(String.format("\\u%04x", (int) c));
            else out.append(c);
        }
        return out.append('"').toString();
    }
}
