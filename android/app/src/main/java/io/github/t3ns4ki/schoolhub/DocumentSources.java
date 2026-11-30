package io.github.t3ns4ki.schoolhub;

import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.net.Uri;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.IOException;
import java.io.InputStream;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.Arrays;

/** SAF JSON is read directly into bounded memory. No plaintext staging file. */
final class DocumentSources {
    private static SharedPreferences prefs(Context context) {
        return context.getSharedPreferences("documents", Context.MODE_PRIVATE);
    }
    static Uri content(String raw) {
        Uri uri = Uri.parse(raw);
        if (raw.length() > 8192 || raw.matches("(?s).*[\\x00-\\x1f\\x7f].*") ||
            !"content".equals(uri.getScheme()) || uri.getAuthority() == null || uri.getAuthority().isEmpty()) throw new SecurityException();
        return uri;
    }
    static Uri resolve(Context context, String source) throws Exception {
        if (source.startsWith("content:")) return content(source);
        File path = new File(source).getCanonicalFile();
        File imports = new File(context.getFilesDir(), "imports").getCanonicalFile();
        if (!imports.equals(path.getParentFile())) return null;
        String original = prefs(context).getString("uri:" + path.getName(), null);
        return original == null ? null : content(original);
    }
    static String source(Context context, String path) throws Exception {
        Uri uri = resolve(context, path);
        return uri == null ? path : uri.toString();
    }
    static String read(InputStream input, int maximum, DocumentJobs.Token operation) throws Exception {
        if (input == null) throw new IOException();
        byte[] buffer = new byte[16384], bytes = null;
        WipingBuffer data = new WipingBuffer();
        try (InputStream owned = input) {
            operation.attach(owned);
            if (maximum < 1 || maximum > 5 * 1024 * 1024) throw new IOException();
            int count, total = 0;
            while ((count = owned.read(buffer)) != -1) {
                operation.check(); total += count;
                if (total > maximum) throw new IOException("Document exceeds limit");
                data.write(buffer, 0, count);
            }
            operation.check(); bytes = data.toByteArray();
            // REPORT malformed UTF-8 rather than silently changing school data.
            return StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes)).toString();
        } finally {
            Arrays.fill(buffer, (byte) 0);
            if (bytes != null) Arrays.fill(bytes, (byte) 0);
            data.wipe();
        }
    }
    private static final class WipingBuffer extends ByteArrayOutputStream {
        void wipe() { Arrays.fill(buf, (byte) 0); reset(); }
    }
    static String digest(Uri uri) throws Exception {
        byte[] value = MessageDigest.getInstance("SHA-256").digest(uri.toString().getBytes(StandardCharsets.UTF_8));
        StringBuilder result = new StringBuilder();
        for (byte b : value) result.append(String.format(java.util.Locale.ROOT, "%02x", b & 255));
        return result.toString();
    }
    static synchronized void discard(Context context, Uri uri) throws Exception {
        if (digest(uri).equals(prefs(context).getString("activeSourceHash", ""))) return;
        try { context.getContentResolver().releasePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION); }
        catch (SecurityException ignored) { /* Session-only providers have no persisted grant. */ }
    }
    static synchronized void activate(Context context, Uri uri, boolean retireLegacy) throws Exception {
        // Only an opaque digest is public metadata. The source URI stays in the encrypted diary.
        SharedPreferences documents = prefs(context);
        if (!documents.edit().putString("activeSourceHash", digest(uri)).commit()) throw new IOException();
        if (!retireLegacy) return; // Existing unverified legacy data is preserved in RAM-only mode.
        File[] copies = new File(context.getFilesDir(), "imports").listFiles();
        if (copies != null) for (File copy : copies) {
            if (copy.exists() && !copy.delete()) throw new IOException();
        }
        for (android.content.UriPermission grant : context.getContentResolver().getPersistedUriPermissions()) {
            if (!grant.getUri().equals(uri)) discard(context, grant.getUri());
        }
        SharedPreferences.Editor edit = documents.edit().remove("active");
        for (String key : documents.getAll().keySet()) if (key.startsWith("uri:")) edit.remove(key);
        if (!edit.commit()) throw new IOException();
    }
}
