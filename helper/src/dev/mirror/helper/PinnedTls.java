package dev.mirror.helper;

import java.io.IOException;
import java.net.Socket;
import java.security.GeneralSecurityException;
import java.security.KeyStore;
import java.security.MessageDigest;
import java.security.PrivateKey;
import java.security.cert.Certificate;
import java.security.cert.CertificateException;
import java.security.cert.X509Certificate;
import javax.net.ssl.KeyManagerFactory;
import javax.net.ssl.SSLContext;
import javax.net.ssl.SSLEngine;
import javax.net.ssl.SSLSocket;
import javax.net.ssl.TrustManager;
import javax.net.ssl.X509ExtendedTrustManager;

/** TLS 1.3 that accepts one certificate from the other side and no other. */
final class PinnedTls {
    private static final String[] PROTOCOLS = {"TLSv1.3"};

    private final SSLContext context;

    PinnedTls(PrivateKey key, X509Certificate own, X509Certificate peer) throws GeneralSecurityException, IOException {
        KeyStore store = KeyStore.getInstance(KeyStore.getDefaultType());
        store.load(null, null);
        store.setKeyEntry("own", key, new char[0], new Certificate[] {own});
        KeyManagerFactory keys = KeyManagerFactory.getInstance(KeyManagerFactory.getDefaultAlgorithm());
        keys.init(store, new char[0]);
        context = SSLContext.getInstance("TLSv1.3");
        context.init(keys.getKeyManagers(), new TrustManager[] {new OnePeer(peer.getEncoded())}, null);
    }

    /** Puts TLS on an accepted connection. The handshake has not run yet. */
    SSLSocket server(Socket raw) throws IOException {
        SSLSocket socket = wrap(raw);
        socket.setUseClientMode(false);
        socket.setNeedClientAuth(true);
        return socket;
    }

    /** The Mac's side, for tests. */
    SSLSocket client(Socket raw) throws IOException {
        SSLSocket socket = wrap(raw);
        socket.setUseClientMode(true);
        return socket;
    }

    private SSLSocket wrap(Socket raw) throws IOException {
        SSLSocket socket = (SSLSocket) context.getSocketFactory()
            .createSocket(raw, raw.getInetAddress().getHostAddress(), raw.getPort(), true);
        socket.setEnabledProtocols(PROTOCOLS);
        return socket;
    }

    /** Names, dates and authorities do not count. The whole certificate has to match. */
    private static final class OnePeer extends X509ExtendedTrustManager {
        private final byte[] expected;

        OnePeer(byte[] expected) {
            this.expected = expected;
        }

        private void check(X509Certificate[] chain) throws CertificateException {
            if (chain == null || chain.length == 0) {
                throw new CertificateException("No certificate arrived. Expected the paired one.");
            }
            if (!MessageDigest.isEqual(chain[0].getEncoded(), expected)) {
                throw new CertificateException("The certificate is not the paired one.");
            }
        }

        @Override
        public void checkClientTrusted(X509Certificate[] chain, String type) throws CertificateException {
            check(chain);
        }

        @Override
        public void checkServerTrusted(X509Certificate[] chain, String type) throws CertificateException {
            check(chain);
        }

        @Override
        public void checkClientTrusted(X509Certificate[] chain, String type, Socket socket) throws CertificateException {
            check(chain);
        }

        @Override
        public void checkServerTrusted(X509Certificate[] chain, String type, Socket socket) throws CertificateException {
            check(chain);
        }

        @Override
        public void checkClientTrusted(X509Certificate[] chain, String type, SSLEngine engine) throws CertificateException {
            check(chain);
        }

        @Override
        public void checkServerTrusted(X509Certificate[] chain, String type, SSLEngine engine) throws CertificateException {
            check(chain);
        }

        @Override
        public X509Certificate[] getAcceptedIssuers() {
            return new X509Certificate[0];
        }
    }
}
