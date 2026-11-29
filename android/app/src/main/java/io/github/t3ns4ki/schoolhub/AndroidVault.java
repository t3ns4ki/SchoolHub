package io.github.t3ns4ki.schoolhub;

import android.content.Context;
import android.content.SharedPreferences;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.Base64;
import java.nio.charset.StandardCharsets;
import java.security.KeyStore;
import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;

/** Only ciphertext is stored; the AES key remains in Android Keystore. */
final class AndroidVault {
    private final String alias;
    private final SharedPreferences prefs;
    AndroidVault(Context context, String name) {
        alias = "SchoolHub." + name;
        prefs = context.getSharedPreferences(name, Context.MODE_PRIVATE);
    }
    private KeyStore store() throws Exception {
        KeyStore ks = KeyStore.getInstance("AndroidKeyStore"); ks.load(null); return ks;
    }
    private SecretKey key(boolean create) throws Exception {
        KeyStore ks = store();
        if (ks.containsAlias(alias)) return (SecretKey) ks.getKey(alias, null);
        if (!create) throw new java.security.KeyStoreException("Key is unavailable");
        KeyGenerator generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore");
        generator.init(new KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256).build());
        return generator.generateKey();
    }
    void write(String value) throws Exception {
        byte[] bytes = value.getBytes(StandardCharsets.UTF_8);
        if (bytes.length > 65536) throw new IllegalArgumentException();
        Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding"); cipher.init(Cipher.ENCRYPT_MODE, key(true));
        String data = Base64.encodeToString(cipher.doFinal(bytes), Base64.NO_WRAP);
        String iv = Base64.encodeToString(cipher.getIV(), Base64.NO_WRAP);
        if (!prefs.edit().putString("ciphertext", data).putString("iv", iv).commit()) throw new java.io.IOException();
    }
    String read() throws Exception {
        String data = prefs.getString("ciphertext", null), iv = prefs.getString("iv", null);
        if (data == null && iv == null) return null;
        if (data == null || iv == null) throw new java.security.KeyStoreException();
        Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
        cipher.init(Cipher.DECRYPT_MODE, key(false), new GCMParameterSpec(128, Base64.decode(iv, Base64.NO_WRAP)));
        return new String(cipher.doFinal(Base64.decode(data, Base64.NO_WRAP)), StandardCharsets.UTF_8);
    }
    void clear() throws Exception {
        if (!prefs.edit().clear().commit()) throw new java.io.IOException();
        KeyStore ks = store(); if (ks.containsAlias(alias)) ks.deleteEntry(alias);
    }
}
