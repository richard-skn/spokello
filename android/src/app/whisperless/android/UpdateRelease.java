package app.whisperless.android;

import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.security.GeneralSecurityException;
import java.security.KeyFactory;
import java.security.MessageDigest;
import java.security.PublicKey;
import java.security.Signature;
import java.security.spec.X509EncodedKeySpec;
import java.util.Arrays;
import java.util.Base64;

/** Policy shared by download and installation. The publisher key is independent of Android signing. */
final class UpdateRelease {
    static final String MANIFEST = "Whisperless-Update-v1.json";
    static final String SIGNATURE = "Whisperless-Update-v1.sig";
    static final int MAX_MANIFEST = 64 * 1024, MAX_SIGNATURE = 72, MAX_APK = 32 * 1024 * 1024;
    final String version;
    final long build, expires, size;
    private final byte[] digest = new byte[32];

    static boolean validVersion(String version) {
        return version.matches("[0-9]{1,8}\\.[0-9]{1,8}\\.[0-9]{1,8}(-(alpha|beta|rc)\\.[0-9]{1,8})?");
    }

    // GitHub release lists include prereleases and may be ordered by publication, not by version.
    static boolean newer(String candidate, String current) {
        if (!validVersion(candidate) || !validVersion(current)) return false;
        String[] a = candidate.split("[.-]"), b = current.split("[.-]");
        for (int i = 0; i < 3; i++) {
            int difference = Integer.parseInt(a[i]) - Integer.parseInt(b[i]);
            if (difference != 0) return difference > 0;
        }
        if (a.length != b.length) return a.length == 3;
        if (a.length == 3) return false;
        int channel = a[3].compareTo(b[3]); // alpha < beta < rc
        return channel == 0 ? Integer.parseInt(a[4]) > Integer.parseInt(b[4]) : channel > 0;
    }

    static void authenticate(byte[] bytes, byte[] signature, String publisher) throws GeneralSecurityException {
        if (bytes.length == 0 || bytes.length > MAX_MANIFEST || signature.length < 8
                || signature.length > MAX_SIGNATURE) throw new GeneralSecurityException();
        PublicKey key = KeyFactory.getInstance("EC").generatePublic(
                new X509EncodedKeySpec(Base64.getDecoder().decode(publisher)));
        Signature verifier = Signature.getInstance("SHA256withECDSA");
        verifier.initVerify(key);
        verifier.update(bytes);
        if (!verifier.verify(signature)) throw new GeneralSecurityException();
    }

    UpdateRelease(String tag, long schema, String version, long build, long expires,
                  String file, long size, String sha256, long now) throws GeneralSecurityException {
        if (schema != 1 || !validVersion(version) || !tag.equals("v" + version)
                || build <= 0 || build > Integer.MAX_VALUE || expires <= now
                || !file.equals("Whisperless-" + version + ".apk") || size <= 0 || size > MAX_APK
                || !sha256.matches("[a-f0-9]{64}")) throw new GeneralSecurityException();
        this.version = version;
        this.build = build;
        this.size = size;
        this.expires = expires;
        for (int i = 0; i < digest.length; i++) {
            digest[i] = (byte) Integer.parseInt(sha256.substring(2 * i, 2 * i + 2), 16);
        }
    }

    // Renewing the signed catalog may change expiry, but never the package for an existing build.
    boolean needsDownload(long installed, UpdateRelease previous) throws GeneralSecurityException {
        if (build <= installed) throw new GeneralSecurityException();
        if (previous == null) return true;
        if (build < previous.build || newer(previous.version, version)) throw new GeneralSecurityException();
        if (build > previous.build) return true;
        if (!version.equals(previous.version) || size != previous.size || !MessageDigest.isEqual(digest, previous.digest))
            throw new GeneralSecurityException();
        return false;
    }

    // Verify the actual bytes, including the final length when HTTP had no Content-Length.
    void verify(InputStream input) throws GeneralSecurityException, IOException {
        verifyAndCopy(input, null);
    }

    void verifyAndCopy(InputStream input, OutputStream target) throws GeneralSecurityException, IOException {
        MessageDigest hash = MessageDigest.getInstance("SHA-256");
        byte[] chunk = new byte[16 * 1024];
        long length = 0;
        int n;
        while ((n = input.read(chunk)) != -1) {
            length += n;
            if (length > size) throw new GeneralSecurityException();
            hash.update(chunk, 0, n);
            if (target != null) target.write(chunk, 0, n);
        }
        if (length != size || !MessageDigest.isEqual(digest, hash.digest())) throw new GeneralSecurityException();
    }

    void requireUpgrade(long installed, String expected, String actual, String apkVersion, long apkBuild,
                        byte[] installedSigner, byte[] apkSigner, long now) throws GeneralSecurityException {
        if (build <= installed || expires <= now || !expected.equals(actual) || !version.equals(apkVersion)
                || apkBuild != build || installedSigner == null || installedSigner.length == 0
                || !Arrays.equals(installedSigner, apkSigner)) throw new GeneralSecurityException();
    }
}
