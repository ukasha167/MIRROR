package dev.mirror.helper;

import dev.mirror.link.FrameReader;
import dev.mirror.link.LinkException;
import dev.mirror.link.LinkMessage;
import dev.mirror.link.LinkMessages;
import dev.mirror.link.LinkMessages.Channel;
import dev.mirror.link.LinkMessages.ErrorCode;
import dev.mirror.link.LinkMessages.Failure;
import dev.mirror.link.LinkMessages.Hello;
import dev.mirror.link.LinkMessages.Side;
import dev.mirror.link.LinkMessages.PhoneScreen;
import dev.mirror.link.LinkMessages.Welcome;
import java.io.BufferedInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.Socket;
import java.util.UUID;
import javax.net.ssl.SSLSocket;

/**
 * One accepted connection, from the TLS handshake to its close.
 *
 * run() reads on its own thread. After Welcome a second thread writes what the queue holds.
 */
final class Connection implements Runnable, HandshakeGate.Guest {
    /** For the TLS handshake and Hello together. */
    static final long HELLO_MS = 5_000;
    /** For the last messages, once the connection has to close. */
    private static final long GOODBYE_MS = 1_000;
    private static final UUID NO_SESSION = new UUID(0, 0);

    private final Socket raw;
    private final Helper helper;
    private SSLSocket socket;
    private InputStream in;
    private OutputStream out;
    private volatile SendQueue queue;
    private volatile ControlConnection control;
    /** Goes out after the queue, as the last message. */
    private volatile byte[] lastWords;
    private volatile Timers.Timer goodbye;

    Connection(Socket raw, Helper helper) {
        this.raw = raw;
        this.helper = helper;
    }

    @Override
    public void run() {
        try {
            FrameReader reader;
            Hello hello;
            Timers.Timer deadline = helper.timers.after(HELLO_MS, this::abort);
            try {
                socket = helper.tls.server(raw);
                socket.startHandshake();
                in = new BufferedInputStream(socket.getInputStream());
                out = socket.getOutputStream();
                reader = new FrameReader(in, Side.MAC);
                hello = readHello(reader);
            } finally {
                deadline.cancel();
                helper.gate.leave(this);
            }
            if (hello != null && helper.connections.add(this)) serve(reader, hello);
        } catch (IOException e) {
            // A stranger, or a network that went away. Both are ordinary.
            Trace.log("A connection ended", e);
        } finally {
            helper.connections.remove(this);
            if (queue != null) queue.close();
            abort();
            Timers.Timer pending = goodbye;
            if (pending != null) pending.cancel();
            close();
        }
    }

    /** True when no session needs this connection. */
    boolean isIdle() {
        ControlConnection known = control;
        return known != null && !known.isBusy();
    }

    /** Ends the connection at once and wakes both threads. The reading thread then closes the socket. */
    @Override
    public void abort() {
        try {
            raw.shutdownInput();
        } catch (IOException e) {
            // Already closed.
        }
        try {
            raw.shutdownOutput();
        } catch (IOException e) {
            // Already closed.
        }
    }

    /** Tells an idle Mac that the helper stops. A session has told its own Mac. */
    void sayGoodbye() {
        ControlConnection known = control;
        if (known != null) known.fail(ErrorCode.HELPER_STOPPING, "The helper stops.");
        else abort();
    }

    private void endSoon() {
        goodbye = helper.timers.after(GOODBYE_MS, this::abort);
    }

    /** Null when the connection has to close. */
    private Hello readHello(FrameReader reader) throws IOException {
        LinkMessage first;
        try {
            first = reader.next();
        } catch (LinkException e) {
            failBeforeWelcome(code(e), e.getMessage());
            return null;
        }
        if (first == null) return null;
        Hello hello = (Hello) first;
        if (hello.major != LinkMessages.MAJOR) {
            failBeforeWelcome(ErrorCode.UNSUPPORTED_VERSION, "The Mac speaks protocol version " + hello.major + "."
                + hello.minor + ". Expected " + LinkMessages.MAJOR + ".x.");
            return null;
        }
        boolean needsSession = hello.channel == Channel.VIDEO || hello.channel == Channel.AUDIO;
        if (needsSession == hello.session.equals(NO_SESSION)) {
            failBeforeWelcome(ErrorCode.MALFORMED_MESSAGE, "Hello for " + hello.channel + " has the session "
                + hello.session + ". Expected an id on VIDEO and AUDIO, and zeros on the others.");
            return null;
        }
        return hello;
    }

    private void serve(FrameReader reader, Hello hello) throws IOException {
        raw.setTcpNoDelay(true);
        raw.setKeepAlive(true);
        switch (hello.channel) {
            case CONTROL: serveControl(reader, hello); break;
            case VIDEO: serveVideo(reader, helper.sessions.find(hello.session)); break;
            case AUDIO: serveAudio(reader, helper.sessions.find(hello.session)); break;
            case FILES: serveFiles(reader); break;
            default: throw new AssertionError(hello.channel);
        }
    }

    private void serveControl(FrameReader reader, Hello hello) throws IOException {
        ControlConnection connection = new ControlConnection(helper.sessions, this::abort, this::endSoon);
        welcome(reader, Channel.CONTROL);
        PhoneScreen screen = hello.minor < LinkMessages.Type.PHONE_SCREEN.since ? null : helper.screen.get();
        if (screen != null) connection.send(screen);
        control = connection;
        startWriter(connection.queue);
        helper.sessions.page().connected(connection, LocalAddressRule.origin(raw.getInetAddress()));
        try {
            connection.serve(reader);
        } catch (LinkException e) {
            ErrorCode code = code(e);
            if (code != null) connection.fail(code, e.getMessage());
        }
        drain();
    }

    private void serveVideo(FrameReader reader, Session session) throws IOException {
        if (session == null) {
            failUnknownSession();
            return;
        }
        // Frames that wait here can be dropped. Those in the kernel's buffer cannot.
        raw.setSendBufferSize(256 * 1024);
        welcome(reader, Channel.VIDEO);
        VideoQueue video = session.attachVideo(this::endSoon);
        if (video == null) return;
        try (Cork cork = helper.corks.of(raw)) {
            out = new Cork.Stream(out, cork);
            serveMedia(reader, video);
        } finally {
            session.detachVideo(video);
        }
    }

    private void serveAudio(FrameReader reader, Session session) throws IOException {
        if (session == null) {
            failUnknownSession();
            return;
        }
        raw.setSendBufferSize(32 * 1024);
        welcome(reader, Channel.AUDIO);
        AudioQueue audio = session.attachAudio(this::endSoon);
        if (audio == null) return;
        try {
            serveMedia(reader, audio);
        } finally {
            session.detachAudio(audio);
        }
    }

    /** Files belong to no session. This thread also writes, because each answer belongs to one message. */
    private void serveFiles(FrameReader reader) throws IOException {
        welcome(reader, Channel.FILES);
        byte[] failure = null;
        try {
            String mistake = new FilesConnection(helper.transfers, helper.sessions.share(), helper.sessions.page(), helper.timers, out, this::abort).serve(reader);
            if (mistake != null) failure = failure(ErrorCode.UNEXPECTED_MESSAGE, mistake);
        } catch (LinkException e) {
            ErrorCode code = code(e);
            if (code != null) failure = failure(code, e.getMessage());
        }
        endSoon();
        if (failure != null) out.write(failure);
        out.flush();
        raw.shutdownOutput();
        drain();
    }

    /** The Mac sends nothing here. Reading shows when it closes the connection. */
    private void serveMedia(FrameReader reader, SendQueue media) throws IOException {
        startWriter(media);
        try {
            LinkMessage message = reader.next();
            if (message == null) return;
            lastWords = failure(ErrorCode.UNEXPECTED_MESSAGE, message.type() + " arrived after Welcome.");
        } catch (LinkException e) {
            ErrorCode code = code(e);
            if (code != null) lastWords = failure(code, e.getMessage());
        }
        media.close();
        drain();
    }

    private void welcome(FrameReader reader, Channel channel) throws IOException {
        out.write(new Welcome(LinkMessages.MAJOR, LinkMessages.MINOR, helper.build, helper.model,
            helper.sessions.count()).frame());
        out.flush();
        reader.open(channel);
    }

    private void startWriter(SendQueue source) {
        queue = source;
        Threads.start("link-write", new QueueWriter(source, out, this::finishOutput));
    }

    /** Runs on the writing thread after its last message. */
    private void finishOutput() {
        try {
            byte[] last = lastWords;
            if (last != null) out.write(last);
            out.flush();
            raw.shutdownOutput();
        } catch (IOException e) {
            // The Mac is gone already.
        }
    }

    private void failUnknownSession() throws IOException {
        failBeforeWelcome(ErrorCode.UNKNOWN_SESSION, "The helper holds no session with the id in Hello.");
    }

    private void failBeforeWelcome(ErrorCode code, String detail) throws IOException {
        if (code == null) return;
        Trace.log("A connection fails with " + code + ": " + detail);
        endSoon();
        out.write(failure(code, detail));
        out.flush();
        raw.shutdownOutput();
        drain();
    }

    /** Closing with unread bytes would reset the connection, and Failure could be lost with it. */
    private void drain() throws IOException {
        byte[] scratch = new byte[4096];
        while (in.read(scratch) >= 0) {
            // Until the Mac closes, or endSoon() does.
        }
    }

    private void close() {
        try {
            if (socket != null) socket.close();
            raw.close();
        } catch (IOException e) {
            // Nothing is left to do.
        }
    }

    private static byte[] failure(ErrorCode code, String detail) {
        return Frames.of(new Failure(code, ControlConnection.shorten(detail)));
    }

    /** Null when the Mac is gone, so there is nobody to tell. */
    private static ErrorCode code(LinkException e) {
        switch (e.kind) {
            case CLOSED_INSIDE_FRAME: return null;
            case PAYLOAD_TOO_LARGE: return ErrorCode.MESSAGE_TOO_LARGE;
            case UNKNOWN_TYPE:
            case WRONG_SIDE:
            case WRONG_CHANNEL: return ErrorCode.UNEXPECTED_MESSAGE;
            default: return ErrorCode.MALFORMED_MESSAGE;
        }
    }
}
