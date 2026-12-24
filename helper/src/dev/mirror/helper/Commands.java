package dev.mirror.helper;

import dev.mirror.link.LinkMessages;
import java.io.BufferedReader;
import java.io.File;
import java.io.IOException;
import java.io.InputStreamReader;
import java.math.BigInteger;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.MessageDigest;
import java.security.cert.X509Certificate;
import java.util.concurrent.TimeUnit;

/** The commands of helper/README.md. Each returns one line of JSON. */
final class Commands {
    static final String VERSION = LinkMessages.MAJOR + "." + LinkMessages.MINOR + "-" + BuildInfo.HASH;
    private static final String ERROR = "error: ";
    private static final long START_SECONDS = 10;

    private final HelperFiles files;

    Commands(HelperFiles files) {
        this.files = files;
    }

    String start() throws IOException, GeneralSecurityException, InterruptedException {
        files.prepare();
        String macHash = hash(Identity.readMac(files));
        Status running = keepOrStop(macHash);
        if (running != null) return running.json() + ",\"started\":false}";
        String answer = launch();
        if (answer.equals(ERROR + Daemon.TAKEN)) {
            running = keepOrStop(macHash);
            if (running != null) return running.json() + ",\"started\":false}";
            answer = launch();
        }
        if (answer.startsWith(ERROR)) throw new IOException(answer.substring(ERROR.length()));
        return Status.parse(answer).json() + ",\"started\":true}";
    }

    String status() throws IOException {
        try (ManagementClient client = ManagementClient.connect()) {
            return client == null ? "{\"running\":false}" : client.status().json() + "}";
        }
    }

    String stop() throws IOException {
        return "{\"running\":false,\"stopped\":" + stopRunning() + "}";
    }

    String forget() throws IOException {
        boolean stopped = stopRunning();
        files.forget();
        return "{\"running\":false,\"stopped\":" + stopped + "}";
    }

    /** What the phone looks like. Starts and changes nothing. */
    String look() {
        return ScreenLook.read().json();
    }

    /** What the new process prints when it cannot start. */
    static String errorLine(Exception e) {
        return ERROR + message(e).replace('\n', ' ');
    }

    static String message(Exception e) {
        return e.getMessage() == null ? e.toString() : e.getMessage();
    }

    static String hash(X509Certificate certificate) throws GeneralSecurityException {
        byte[] hash = MessageDigest.getInstance("SHA-256").digest(certificate.getEncoded());
        return String.format("%064x", new BigInteger(1, hash));
    }

    /** The running helper when it is this build with this Mac. Any other one is stopped. */
    private static Status keepOrStop(String macHash) throws IOException {
        try (ManagementClient client = ManagementClient.connect()) {
            if (client == null) return null;
            try {
                Status status = client.status();
                if (status.matches(VERSION, macHash)) return status;
            } catch (IOException e) {
                // An older build, or one that hangs.
            }
            client.stop();
            return null;
        }
    }

    private static boolean stopRunning() throws IOException {
        try (ManagementClient client = ManagementClient.connect()) {
            if (client == null) return false;
            client.stop();
            return true;
        }
    }

    /** Starts the daemon in its own session, so that it outlives adb. Returns its first line. */
    private String launch() throws IOException, InterruptedException {
        ProcessBuilder builder = new ProcessBuilder("setsid", "app_process", "/", Main.class.getName(), Main.DAEMON);
        builder.environment().put("CLASSPATH", System.getProperty("java.class.path"));
        builder.directory(new File("/"));
        builder.redirectInput(new File("/dev/null"));
        builder.redirectError(new File("/dev/null"));
        Process daemon = builder.start();

        String[] line = new String[1];
        Thread reading = Threads.start("first-line", () -> {
            try {
                line[0] = new BufferedReader(new InputStreamReader(daemon.getInputStream(), StandardCharsets.UTF_8)).readLine();
            } catch (IOException e) {
                line[0] = errorLine(e);
            }
        });
        reading.join(TimeUnit.SECONDS.toMillis(START_SECONDS));
        if (line[0] != null) return line[0];
        daemon.destroyForcibly();
        return ERROR + "The helper did not start within " + START_SECONDS + " s, or ended at once. See logcat.";
    }
}
