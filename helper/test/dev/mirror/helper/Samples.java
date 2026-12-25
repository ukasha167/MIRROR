package dev.mirror.helper;

import dev.mirror.link.LinkMessages.AudioCodec;
import dev.mirror.link.LinkMessages.OpenSession;
import dev.mirror.link.LinkMessages.VideoCodec;
import java.security.KeyPair;
import java.security.KeyPairGenerator;
import java.security.cert.X509Certificate;
import java.security.spec.ECGenParameterSpec;
import java.util.UUID;

/** Values that several tests use. */
final class Samples {
    static final UUID ID = new UUID(1, 2);

    private Samples() {}

    static OpenSession open(UUID id, int width, int height, String app) {
        return new OpenSession(id, width, height, 420, 60, true, VideoCodec.H265, 8_000_000, AudioCodec.PCM, app);
    }

    static OpenSession open(UUID id) {
        return open(id, 1080, 2340, "");
    }

    static SessionRequest request(UUID id) {
        return SessionRequest.of(open(id));
    }

    /** A phone that does nothing but open Mirror Home. */
    static PhoneParts phone(HomeScreen home) {
        return new PhoneParts(home, new FakeTasks(), new FakeScreen(), new FakeData(), new FakeSound(), new FakeApps());
    }

    static KeyPair key() throws Exception {
        KeyPairGenerator generator = KeyPairGenerator.getInstance("EC");
        generator.initialize(new ECGenParameterSpec("secp256r1"));
        return generator.generateKeyPair();
    }

    static X509Certificate certificate(KeyPair key) throws Exception {
        return SelfSigned.create(key, "Test Mac");
    }
}
