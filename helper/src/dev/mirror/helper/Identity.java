package dev.mirror.helper;

import java.io.IOException;
import java.nio.file.Files;
import java.security.GeneralSecurityException;
import java.security.KeyFactory;
import java.security.KeyPair;
import java.security.KeyPairGenerator;
import java.security.PrivateKey;
import java.security.cert.X509Certificate;
import java.security.spec.ECGenParameterSpec;
import java.security.spec.PKCS8EncodedKeySpec;

/** The phone's key and certificate, and the certificate of the paired Mac. */
final class Identity {
    final PrivateKey key;
    final X509Certificate phone;
    final X509Certificate mac;

    private Identity(PrivateKey key, X509Certificate phone, X509Certificate mac) {
        this.key = key;
        this.phone = phone;
        this.mac = mac;
    }

    /** Reads the paired Mac's certificate. Fails when no Mac is paired. */
    static X509Certificate readMac(HelperFiles files) throws IOException, GeneralSecurityException {
        if (!Files.isRegularFile(files.macCertificate)) {
            throw new IOException("No Mac is paired. Expected its certificate in " + files.macCertificate + ".");
        }
        X509Certificate mac = SelfSigned.parse(Files.readAllBytes(files.macCertificate));
        if (mac == null) throw new IOException(files.macCertificate + " holds no certificate.");
        return mac;
    }

    /** Makes the phone's key the first time. */
    static Identity load(HelperFiles files) throws IOException, GeneralSecurityException {
        X509Certificate mac = readMac(files);
        if (!Files.exists(files.phoneKey) || !Files.exists(files.phoneCertificate)) create(files);
        PrivateKey key = KeyFactory.getInstance("EC")
            .generatePrivate(new PKCS8EncodedKeySpec(Files.readAllBytes(files.phoneKey)));
        return new Identity(key, SelfSigned.parse(Files.readAllBytes(files.phoneCertificate)), mac);
    }

    private static void create(HelperFiles files) throws IOException, GeneralSecurityException {
        KeyPairGenerator generator = KeyPairGenerator.getInstance("EC");
        generator.initialize(new ECGenParameterSpec("secp256r1"));
        KeyPair pair = generator.generateKeyPair();
        X509Certificate certificate = SelfSigned.create(pair, "Mirror phone");
        files.write(files.phoneKey, pair.getPrivate().getEncoded());
        files.write(files.phoneCertificate, certificate.getEncoded());
    }
}
