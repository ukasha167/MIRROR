package dev.mirror.helper;

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.math.BigInteger;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.KeyPair;
import java.security.SecureRandom;
import java.security.Signature;
import java.security.cert.CertificateFactory;
import java.security.cert.X509Certificate;

/**
 * Makes a self-signed certificate for a P-256 key. Android has no public API for this outside
 * its key store, which the shell user cannot use.
 *
 * <pre>
 * Certificate, ASN.1 DER. Each value is: tag (1 byte), length (1 to 3 bytes), content.
 *
 * SEQUENCE
 *   SEQUENCE                       the part that is signed
 *     [0] INTEGER 2                version 3
 *     INTEGER                      random serial number
 *     SEQUENCE OID                 ecdsa-with-SHA256
 *     SEQUENCE SET SEQUENCE        issuer: common name, UTF8String
 *     SEQUENCE UTCTime, GeneralizedTime   valid from 2025 to 2060
 *     SEQUENCE SET SEQUENCE        subject, the same as the issuer
 *     SubjectPublicKeyInfo         from Java
 *   SEQUENCE OID                   ecdsa-with-SHA256
 *   BIT STRING                     signature
 * </pre>
 *
 * The dates do not matter: each side compares the whole certificate with the one it saved.
 */
final class SelfSigned {
    private static final byte[] ECDSA_WITH_SHA256 = {0x06, 0x08, 0x2a, (byte) 0x86, 0x48, (byte) 0xce, 0x3d, 0x04, 0x03, 0x02};
    private static final byte[] COMMON_NAME = {0x06, 0x03, 0x55, 0x04, 0x03};
    private static final byte[] VERSION_3 = {0x02, 0x01, 0x02};

    private SelfSigned() {}

    static X509Certificate create(KeyPair key, String name) throws GeneralSecurityException {
        byte[] algorithm = der(0x30, ECDSA_WITH_SHA256);
        byte[] fullName = der(0x30, der(0x31, der(0x30, COMMON_NAME, der(0x0c, name.getBytes(StandardCharsets.UTF_8)))));
        byte[] validity = der(0x30, der(0x17, ascii("250101000000Z")), der(0x18, ascii("20600101000000Z")));
        BigInteger serial = new BigInteger(64, new SecureRandom()).setBit(62);
        byte[] content = der(0x30, der(0xa0, VERSION_3), der(0x02, serial.toByteArray()), algorithm, fullName,
            validity, fullName, key.getPublic().getEncoded());

        Signature signature = Signature.getInstance("SHA256withECDSA");
        signature.initSign(key.getPrivate());
        signature.update(content);
        byte[] certificate = der(0x30, content, algorithm, der(0x03, new byte[] {0}, signature.sign()));
        return parse(certificate);
    }

    static X509Certificate parse(byte[] certificate) throws GeneralSecurityException {
        return (X509Certificate) CertificateFactory.getInstance("X.509")
            .generateCertificate(new ByteArrayInputStream(certificate));
    }

    private static byte[] ascii(String text) {
        return text.getBytes(StandardCharsets.US_ASCII);
    }

    private static byte[] der(int tag, byte[]... parts) {
        int length = 0;
        for (byte[] part : parts) length += part.length;
        ByteArrayOutputStream out = new ByteArrayOutputStream(length + 4);
        out.write(tag);
        if (length >= 0x100) {
            out.write(0x82);
            out.write(length >> 8);
        } else if (length >= 0x80) {
            out.write(0x81);
        }
        out.write(length);
        for (byte[] part : parts) out.write(part, 0, part.length);
        return out.toByteArray();
    }
}
