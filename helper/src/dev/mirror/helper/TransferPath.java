package dev.mirror.helper;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;

/** Checks names that come from the network, and finds a free one. The Mac cleans names before it sends them. */
final class TransferPath {
    /** Android allows 255 bytes. The rest is room for " (12)". */
    static final int LONGEST_NAME = 240;
    private static final int DEEPEST = 64;
    /** Android refuses these in shared storage. */
    private static final String FORBIDDEN = "\"*/:<>?\\|";

    private TransferPath() {}

    /** The names in a path such as "Trip/day 1/a.jpg". Throws BadNameException for one that Android or this helper refuses. */
    static String[] split(String path) throws BadNameException {
        String[] names = path.split("/", -1);
        if (names.length > DEEPEST) throw new BadNameException("The path has " + names.length + " levels. Expected at most " + DEEPEST + ".");
        for (String name : names) check(name);
        return names;
    }

    private static void check(String name) throws BadNameException {
        if (name.isEmpty() || name.equals(".") || name.equals("..")) {
            throw new BadNameException("The path has the name \"" + name + "\". Expected a real name.");
        }
        int length = name.getBytes(StandardCharsets.UTF_8).length;
        if (length > LONGEST_NAME) {
            throw new BadNameException("A name has " + length + " bytes. Expected at most " + LONGEST_NAME + ".");
        }
        for (int i = 0; i < name.length(); i++) {
            char letter = name.charAt(i);
            if (letter < 0x20 || letter == 0x7f || FORBIDDEN.indexOf(letter) >= 0) {
                throw new BadNameException("A name has the character " + (int) letter + ", which Android refuses.");
            }
        }
    }

    /** name in this directory, or "name (1).ext" and so on when it is taken. A folder keeps its dots: "v1.2 (1)". */
    static Path free(Path directory, String name, boolean isFolder) {
        int dot = isFolder ? -1 : name.lastIndexOf('.');
        String base = dot > 0 ? name.substring(0, dot) : name;
        String extension = dot > 0 ? name.substring(dot) : "";
        Path path = directory.resolve(name);
        for (int i = 1; Files.exists(path, LinkOption.NOFOLLOW_LINKS); i++) {
            path = directory.resolve(base + " (" + i + ")" + extension);
        }
        return path;
    }

    static final class BadNameException extends Exception {
        private static final long serialVersionUID = 1;

        BadNameException(String message) {
            super(message);
        }
    }
}
