package app.whisperless.android;

import android.content.SharedPreferences;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.Base64;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.KeyStore;
import java.util.Arrays;
import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;

/** Keep each provider's token sealed under a separate, non-exportable Android Keystore key. */
final class Keys {
    private static final String STORE = "AndroidKeyStore";
    private static final String CIPHER = "AES/GCM/NoPadding";
    private static final String GITHUB = "whisperless.updates.github";
    private final SharedPreferences preferences;

    Keys(SharedPreferences preferences) {
        this.preferences = preferences;
    }

    private static String alias(Provider provider) {
        if (provider == Provider.DEVICE) throw new IllegalArgumentException();
        return "whisperless." + provider.name();
    }

    boolean has(Provider provider) {
        return preferences.contains(alias(provider));
    }

    boolean hasGitHub() { return preferences.contains(GITHUB); }

    void saveGitHub(String value) throws GeneralSecurityException, IOException {
        if (!UpdateHttp.accepts(value)) throw new IllegalArgumentException();
        seal(GITHUB, value);
    }

    String readGitHub() throws GeneralSecurityException, IOException {
        if (!hasGitHub()) return null;
        String value = open(GITHUB);
        if (!UpdateHttp.accepts(value)) throw new GeneralSecurityException();
        return value;
    }

    void removeGitHub() throws GeneralSecurityException, IOException {
        erase(GITHUB);
    }

    private static KeyStore store() throws GeneralSecurityException, IOException {
        KeyStore store = KeyStore.getInstance(STORE);
        store.load(null);
        return store;
    }

    void save(Provider provider, String value) throws GeneralSecurityException, IOException {
        if (!provider.accepts(value)) throw new IllegalArgumentException();
        seal(alias(provider), value);
    }

    private void seal(String alias, String value) throws GeneralSecurityException, IOException {
        SecretKey key = (SecretKey) store().getKey(alias, null);
        if (key == null) {
            KeyGenerator generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, STORE);
            generator.init(new KeyGenParameterSpec.Builder(alias,
                    KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                    .setKeySize(256).build());
            key = generator.generateKey();
        }
        Cipher cipher = Cipher.getInstance(CIPHER);
        cipher.init(Cipher.ENCRYPT_MODE, key);
        cipher.updateAAD(alias.getBytes(StandardCharsets.US_ASCII));
        byte[] plain = value.getBytes(StandardCharsets.US_ASCII);
        try {
            byte[] iv = cipher.getIV();
            if (iv.length != 12) throw new GeneralSecurityException();
            byte[] sealed = cipher.doFinal(plain);
            byte[] payload = Arrays.copyOf(iv, iv.length + sealed.length);
            System.arraycopy(sealed, 0, payload, iv.length, sealed.length);
            if (!preferences.edit().putString(alias, Base64.encodeToString(payload, Base64.NO_WRAP))
                    .commit()) throw new IOException();
        } finally {
            Arrays.fill(plain, (byte) 0);
        }
    }

    String read(Provider provider) throws GeneralSecurityException, IOException {
        String value = open(alias(provider));
        if (!provider.accepts(value)) throw new GeneralSecurityException();
        return value;
    }

    private String open(String alias) throws GeneralSecurityException, IOException {
        byte[] payload = Base64.decode(preferences.getString(alias, ""), Base64.NO_WRAP);
        if (payload.length <= 28 || payload.length > 1052) throw new GeneralSecurityException();
        Cipher cipher = Cipher.getInstance(CIPHER);
        cipher.init(Cipher.DECRYPT_MODE, store().getKey(alias, null),
                new GCMParameterSpec(128, payload, 0, 12));
        cipher.updateAAD(alias.getBytes(StandardCharsets.US_ASCII));
        byte[] plain = cipher.doFinal(payload, 12, payload.length - 12);
        try {
            return new String(plain, StandardCharsets.US_ASCII);
        } finally {
            Arrays.fill(plain, (byte) 0);
        }
    }

    void remove(Provider provider) throws GeneralSecurityException, IOException {
        erase(alias(provider));
    }

    private void erase(String alias) throws GeneralSecurityException, IOException {
        store().deleteEntry(alias);
        if (!preferences.edit().remove(alias).commit()) throw new IOException();
    }
}
