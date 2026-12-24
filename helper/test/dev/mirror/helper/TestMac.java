package dev.mirror.helper;

import dev.mirror.link.FrameReader;
import dev.mirror.link.LinkMessage;
import dev.mirror.link.LinkMessages;
import dev.mirror.link.LinkMessages.Channel;
import dev.mirror.link.LinkMessages.Hello;
import dev.mirror.link.LinkMessages.Side;
import dev.mirror.link.LinkMessages.Welcome;
import java.io.BufferedInputStream;
import java.io.Closeable;
import java.io.IOException;
import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.security.KeyPair;
import java.security.cert.X509Certificate;
import java.util.UUID;
import javax.net.ssl.SSLSocket;

/** A small Mac: opens channels to a helper. */
final class TestMac {
    static final UUID NONE = new UUID(0, 0);

    private final PinnedTls tls;
    private final InetSocketAddress address;

    TestMac(KeyPair key, X509Certificate own, X509Certificate phone, String host, int port) throws Exception {
        tls = new PinnedTls(key.getPrivate(), own, phone);
        address = new InetSocketAddress(host, port);
    }

    /** One connection. */
    static final class Link implements Closeable {
        final SSLSocket socket;
        final FrameReader reader;
        private final OutputStream out;

        Link(SSLSocket socket) throws IOException {
            this.socket = socket;
            reader = new FrameReader(new BufferedInputStream(socket.getInputStream(), 1 << 16), Side.PHONE);
            out = socket.getOutputStream();
        }

        synchronized void send(LinkMessage message) throws IOException {
            sendRaw(message.frame());
        }

        synchronized void sendRaw(byte[] bytes) throws IOException {
            out.write(bytes);
            out.flush();
        }

        /** The next message of this kind. Others are skipped. Fails when the connection closes. */
        <T extends LinkMessage> T next(Class<T> kind) throws IOException {
            while (true) {
                LinkMessage message = reader.next();
                if (message == null) throw new IOException("closed, expected " + kind.getSimpleName());
                if (kind.isInstance(message)) return kind.cast(message);
            }
        }

        /** True when the helper closes the connection. */
        boolean ends() {
            try {
                while (reader.next() != null) {
                    // Skip.
                }
                return true;
            } catch (java.net.SocketTimeoutException e) {
                return false;
            } catch (IOException e) {
                return true;
            }
        }

        @Override
        public void close() throws IOException {
            socket.close();
        }
    }

    Socket raw() throws IOException {
        Socket raw = new Socket();
        raw.connect(address, 5_000);
        raw.setTcpNoDelay(true);
        raw.setSoTimeout(15_000);
        return raw;
    }

    /** TLS without a Hello. */
    Link secure() throws IOException {
        SSLSocket socket = tls.client(raw());
        socket.startHandshake();
        return new Link(socket);
    }

    /** A channel after its Welcome. */
    Link open(Channel channel, UUID session) throws IOException {
        Link link = secure();
        link.send(new Hello(LinkMessages.MAJOR, LinkMessages.MINOR, channel, session, "test"));
        link.next(Welcome.class);
        link.reader.open(channel);
        return link;
    }

    Link control() throws IOException {
        return open(Channel.CONTROL, NONE);
    }
}
