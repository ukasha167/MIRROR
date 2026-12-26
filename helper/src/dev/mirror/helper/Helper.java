package dev.mirror.helper;

import dev.mirror.link.LinkMessages.PhoneScreen;
import java.io.IOException;
import java.net.BindException;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.security.GeneralSecurityException;
import java.util.function.Supplier;

/** The listening half of the helper: accepts connections and holds what they share. */
final class Helper {
    static final int PORT = 47113;
    private static final int BACKLOG = 16;
    private static final long GOODBYE_MS = 1_500;

    final Timers timers;
    final PinnedTls tls;
    final SessionRegistry sessions;
    final ConnectionTable connections = new ConnectionTable();
    final String build;
    final String model;
    final Cork.Maker corks;
    final Transfers transfers;
    /** Gives null when the size is not known. */
    final Supplier<PhoneScreen> screen;
    final HandshakeGate gate = new HandshakeGate();
    private final ServerSocket server;

    Helper(Identity identity, Timers timers, Child.Starter starter, PhoneParts phone, Cork.Maker corks,
            Transfers transfers, Supplier<PhoneScreen> screen, int port, String build, String model) throws IOException, GeneralSecurityException {
        this.timers = timers;
        this.build = build;
        this.model = model;
        this.corks = corks;
        this.transfers = transfers;
        this.screen = screen;
        tls = new PinnedTls(identity.key, identity.phone, identity.mac);
        sessions = new SessionRegistry(timers, starter, phone, new TaskWorkers());
        server = bind(port);
    }

    int port() {
        return server.getLocalPort();
    }

    void start() {
        Threads.start("accept", this::accept);
    }

    /** Ends the sessions and tells every connected Mac. */
    void stop() throws InterruptedException {
        closeServer();
        sessions.stop();
        connections.stop(GOODBYE_MS);
    }

    /** The preferred port, or any free one when another program holds it. */
    private static ServerSocket bind(int preferred) throws IOException {
        try {
            return bindTo(preferred);
        } catch (BindException e) {
            return bindTo(0);
        }
    }

    private static ServerSocket bindTo(int port) throws IOException {
        ServerSocket socket = new ServerSocket();
        try {
            // Without this, a restart could not have the port while old connections time out.
            socket.setReuseAddress(true);
            socket.bind(new InetSocketAddress(port), BACKLOG);
            return socket;
        } catch (IOException e) {
            socket.close();
            throw e;
        }
    }

    private void accept() {
        while (true) {
            try {
                admit(server.accept());
            } catch (IOException e) {
                if (server.isClosed()) return;
                Trace.log("accept() failed", e);
                // Too many open files, for example. Trying again at once would keep the CPU busy.
                try {
                    Thread.sleep(200);
                } catch (InterruptedException stop) {
                    return;
                }
            }
        }
    }

    private void admit(Socket raw) throws IOException {
        Connection connection = new Connection(raw, this);
        String refusal = LocalAddressRule.refusal(raw.getLocalAddress());
        if (refusal == null) refusal = enterGate(raw, connection);
        if (refusal != null) {
            Trace.log("Refused a connection: " + refusal);
            raw.close();
            return;
        }
        Threads.start("link-read", connection);
    }

    /** Null when the connection has a place, otherwise the reason. */
    private String enterGate(Socket raw, Connection connection) {
        InetAddress remote = LocalAddressRule.origin(raw.getInetAddress());
        // An app could open them faster than the Mac's handshake takes, and would end it each time.
        if (remote.isLoopbackAddress() && gate.isFull(remote) && PeerProgram.isApp(raw)) {
            return "an app on the phone holds too many";
        }
        return gate.enter(remote, connection) ? null : "too many connections end their handshake";
    }

    private void closeServer() {
        try {
            server.close();
        } catch (IOException e) {
            Trace.log("Could not close the port", e);
        }
    }
}
