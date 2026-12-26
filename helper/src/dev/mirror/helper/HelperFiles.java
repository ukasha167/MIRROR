package dev.mirror.helper;

import java.io.IOException;
import java.nio.file.DirectoryStream;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.nio.file.StandardCopyOption;
import java.nio.file.StandardOpenOption;
import java.nio.file.attribute.PosixFilePermission;
import java.nio.file.attribute.PosixFilePermissions;
import java.util.Set;

/**
 * The helper's directory. Only the shell user can read it.
 *
 * <pre>
 * helper.jar         this program, put there by the Mac
 * scrcpy-server      our scrcpy fork, put there by the Mac
 * mac.crt            the paired Mac's certificate, DER or PEM, put there at pairing
 * phone.key          our key, PKCS #8
 * phone.crt          our certificate, DER
 * server-ID.jar      one session's copy of scrcpy-server
 * </pre>
 */
final class HelperFiles {
    static final Path DEFAULT_DIRECTORY = Paths.get("/data/local/tmp/mirror-helper");
    private static final Set<PosixFilePermission> OWNER_FILE = PosixFilePermissions.fromString("rw-------");
    private static final Set<PosixFilePermission> OWNER_DIRECTORY = PosixFilePermissions.fromString("rwx------");

    final Path directory;
    final Path server;
    final Path macCertificate;
    final Path phoneKey;
    final Path phoneCertificate;
    /** Files of the Mac that an app on the phone reads. */
    final Path shared;

    HelperFiles(Path directory) {
        this.directory = directory;
        server = directory.resolve("scrcpy-server");
        macCertificate = directory.resolve("mac.crt");
        phoneKey = directory.resolve("phone.key");
        phoneCertificate = directory.resolve("phone.crt");
        shared = directory.resolve("shared");
    }

    /** Makes the directory if needed, and closes it and what the Mac put there to other users. */
    void prepare() throws IOException {
        Files.createDirectories(directory);
        if (!Files.isDirectory(directory, LinkOption.NOFOLLOW_LINKS)) {
            throw new IOException(directory + " is a link. Expected a directory.");
        }
        Files.setPosixFilePermissions(directory, OWNER_DIRECTORY);
        try (DirectoryStream<Path> files = Files.newDirectoryStream(directory)) {
            for (Path file : files) {
                if (Files.isRegularFile(file, LinkOption.NOFOLLOW_LINKS)) {
                    Files.setPosixFilePermissions(file, OWNER_FILE);
                }
            }
        }
    }

    /** Writes a new file that is closed to others from its first byte, then puts it in place. */
    void write(Path file, byte[] content) throws IOException {
        Path part = directory.resolve(file.getFileName() + ".part");
        Files.deleteIfExists(part);
        Files.createFile(part, PosixFilePermissions.asFileAttribute(OWNER_FILE));
        Files.write(part, content, StandardOpenOption.WRITE);
        Files.move(part, file, StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE);
    }

    /** scrcpy-server deletes its own file when it starts, so each session gets a copy. */
    Path copyServer(String sessionId) throws IOException {
        if (!Files.isRegularFile(server)) {
            throw new IOException(server + " is missing. Mirror on the Mac puts it there.");
        }
        Path copy = directory.resolve("server-" + sessionId + ".jar");
        write(copy, Files.readAllBytes(server));
        return copy;
    }

    /** Deletes what a helper that was killed left. Call this only while no helper runs. */
    void removeLeftovers() throws IOException {
        try (DirectoryStream<Path> files = Files.newDirectoryStream(directory, "{server-*.jar,*.part}")) {
            for (Path file : files) Files.deleteIfExists(file);
        }
    }

    /** Ends the pairing. */
    void forget() throws IOException {
        Files.deleteIfExists(phoneKey);
        Files.deleteIfExists(phoneCertificate);
        Files.deleteIfExists(macCertificate);
    }
}
