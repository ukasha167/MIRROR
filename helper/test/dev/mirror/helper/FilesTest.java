package dev.mirror.helper;

import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.attribute.PosixFilePermissions;
import java.util.stream.Stream;

/** The helper's directory, its identity and its status line. */
public final class FilesTest {
    private interface Body {
        void run(HelperFiles files) throws Exception;
    }

    private static void inDirectory(Body body) throws Exception {
        Path root = Files.createTempDirectory("mirror-helper-test");
        try {
            HelperFiles files = new HelperFiles(root.resolve("mirror-helper"));
            files.prepare();
            body.run(files);
        } finally {
            try (Stream<Path> all = Files.walk(root)) {
                all.sorted(java.util.Comparator.reverseOrder()).forEach(path -> path.toFile().delete());
            }
        }
    }

    private static String mode(Path path) throws Exception {
        return PosixFilePermissions.toString(Files.getPosixFilePermissions(path));
    }

    public static void identityIsKeptAndClosedToOthers() throws Exception {
        inDirectory(files -> {
            Check.fails("No Mac is paired", () -> Identity.load(files));
            Check.isTrue(!Files.exists(files.phoneKey), "no key without a Mac");
            Files.write(files.macCertificate, Samples.certificate(Samples.key()).getEncoded());
            files.prepare();
            Identity first = Identity.load(files);
            first.phone.verify(first.phone.getPublicKey());
            Identity second = Identity.load(files);
            Check.equal(first.phone, second.phone);
            Check.equal(first.key, second.key);
            Check.equal("rwx------", mode(files.directory));
            for (Path file : new Path[] {files.phoneKey, files.phoneCertificate, files.macCertificate}) {
                Check.equal("rw-------", mode(file));
            }
        });
    }

    public static void leftoversAndForget() throws Exception {
        inDirectory(files -> {
            Check.fails("scrcpy-server is missing", () -> files.copyServer("4d520001"));
            Files.write(files.server, new byte[] {1, 2});
            Path copy = files.copyServer("4d520001");
            Check.equal("rw-------", mode(copy));
            Files.write(files.directory.resolve("phone.key.part"), new byte[1]);
            files.removeLeftovers();
            Check.isTrue(!Files.exists(copy) && Files.exists(files.server), "only copies go");
            Files.write(files.macCertificate, Samples.certificate(Samples.key()).getEncoded());
            Identity.load(files);
            files.forget();
            try (Stream<Path> left = Files.list(files.directory)) {
                Check.equal(1L, left.count());
            }
        });
    }

    public static void statusLine() throws Exception {
        Status status = new Status("1.0-abc", "00ff", 47113, 42, 3, "MIIB+/=");
        Status read = Status.parse(status.line());
        Check.isTrue(read.matches("1.0-abc", "00ff") && !read.matches("1.0-abd", "00ff"), "build and Mac");
        Check.isTrue(!read.matches("1.0-abc", "00fe"), "another Mac");
        Check.equal("{\"running\":true,\"version\":\"1.0-abc\",\"port\":47113,\"pid\":42,\"certificate\":\"MIIB+/=\",\"sessions\":3",
            read.json());
        Check.fails("Expected 6", () -> Status.parse("1.0-abc 1"));
        Check.equal("\"a\\\"b\\u000a\"", Status.quote("a\"b\n"));
    }
}
