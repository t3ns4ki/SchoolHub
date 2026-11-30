package io.github.t3ns4ki.schoolhub;

import android.Manifest;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.ApplicationInfo;
import android.content.pm.PackageManager;
import android.content.res.Configuration;
import android.graphics.drawable.Drawable;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import io.flutter.embedding.android.FlutterActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

/** Phone platform services. All file/database/keystore work is off the UI thread. */
public class MainActivity extends FlutterActivity {
    private static final String CHANNEL = "io.github.t3ns4ki.SchoolHub/desktop";
    private static final int PICK_DOCUMENT = 21320, NOTIFICATIONS = 21321;
    private static final String REMINDERS = "schoolhub_reminders";
    private final ExecutorService worker = Executors.newSingleThreadExecutor();
    private final Handler main = new Handler(Looper.getMainLooper());
    private final DocumentJobs documentJobs = new DocumentJobs(action -> main.post(action), 60000);
    private MethodChannel channel;
    private MethodChannel.Result picker, permission;
    private boolean pickingSave, pickingImage;

    @Override public void configureFlutterEngine(FlutterEngine engine) {
        super.configureFlutterEngine(engine);
        channel = new MethodChannel(engine.getDartExecutor().getBinaryMessenger(), CHANNEL);
        channel.setMethodCallHandler(this::handle);
    }
    @Override public List<String> getDartEntrypointArgs() {
        if ((getApplicationInfo().flags & ApplicationInfo.FLAG_DEBUGGABLE) != 0 &&
            getIntent().getBooleanExtra("schoolhubSelfTest", false)) {
            File folder = new File(getCacheDir(), "self-test"); folder.mkdirs();
            List<String> args = new ArrayList<>(Arrays.asList("--self-test", "--glass", "--self-test-report=" + new File(folder, "report.json").getPath()));
            if (getIntent().getBooleanExtra("schoolhubDefaultData", false)) args.add("--self-test-use-default-data");
            return args;
        }
        return super.getDartEntrypointArgs();
    }
    private interface Work { Object run() throws Exception; }
    private void io(MethodChannel.Result result, String code, String message, Work work) {
        worker.execute(() -> {
            try {
                Object value = work.run();
                main.post(() -> { if (!isDestroyed()) result.success(value); });
            } catch (Exception ignored) {
                main.post(() -> { if (!isDestroyed()) result.error(code, message, null); });
            }
        });
    }
    private void documentIo(MethodChannel.Result result, String code, DocumentJobs.Work work) {
        documentJobs.submit(work, new DocumentJobs.Callback() {
            @Override public void success(Object value) { if (!isDestroyed()) result.success(value); }
            @Override public void failed(boolean busy) {
                if (!isDestroyed()) result.error(busy ? "FILE_BUSY" : code,
                    busy ? "A document provider is still busy. Retry or restart the application." : "The document operation failed or timed out. Select it again.", null);
            }
        });
    }
    private static String text(MethodCall call, String key) {
        Object value = call.argument(key); return value instanceof String ? (String) value : "";
    }
    private void handle(MethodCall call, MethodChannel.Result result) {
        switch (call.method) {
            case "dataDirectory":
                io(result, "STORAGE", "App storage is unavailable", () -> {
                    File dir = new File(getFilesDir(), "schoolhub");
                    if (!dir.isDirectory() && !dir.mkdirs()) throw new java.io.IOException();
                    return dir.getCanonicalPath();
                }); break;
            case "cacheDirectory": result.success(getCacheDir().getAbsolutePath()); break;
            case "database":
                if ("clear".equals(text(call,"operation")) || "clearCache".equals(text(call,"operation"))) documentJobs.cancelActive();
                io(result, "DATABASE", "Could not read or update local data", () ->
                    new AndroidStore(getApplicationContext()).run(text(call, "path"), text(call, "operation"), text(call, "arguments")));
                break;
            case "appearance": result.success(appearance()); break;
            case "iconInfo":
                Drawable icon = getApplicationInfo().loadIcon(getPackageManager());
                Map<String, Object> info = new HashMap<>();
                info.put("name", getPackageName());
                info.put("sizes", Arrays.asList(Math.max(1, icon.getIntrinsicWidth())));
                result.success(info); break;
            case "choose": choose(call, result); break;
            case "documentSource":
                io(result, "FILE_ACCESS", "Could not identify the selected source", () -> DocumentSources.source(this, text(call, "path"))); break;
            case "readDocument":
                documentIo(result, "FILE_ACCESS", operation -> {
                    Uri uri = DocumentSources.content(text(call, "path"));
                    Object limit = call.argument("maximum");
                    if (!(limit instanceof Integer) || (Integer) limit < 1 || (Integer) limit > 5 * 1024 * 1024) throw new java.io.IOException();
                    return DocumentSources.read(getContentResolver().openInputStream(uri), (Integer) limit, operation);
                }); break;
            case "refreshFile":
                io(result, "FILE_ACCESS", "Could not identify the selected source", () -> {
                    if (DocumentSources.resolve(this, text(call, "path")) == null) throw new java.io.IOException();
                    return null; // Read by readDocument, never copied to a plaintext file.
                }); break;
            case "sameDocument":
                io(result, "FILE_ACCESS", "Could not identify the selected document", () -> AndroidStore.sameDocument(this, text(call,"first"), text(call,"second"))); break;
            case "discardDocuments":
                documentJobs.cancelActive();
                io(result, "FILE_ACCESS", "Could not clear imported documents", () -> { new AndroidStore(this).clearImportedCopies(); return null; }); break;
            case "discardSelection":
                io(result, "FILE_ACCESS", "Could not clear the selected copy", () -> {
                    if (text(call, "path").startsWith("content:")) {
                        DocumentSources.discard(this, DocumentSources.content(text(call, "path"))); return null;
                    }
                    File file = new File(text(call, "path")).getCanonicalFile();
                    File imports = new File(getFilesDir(), "imports").getCanonicalFile();
                    File images = new File(getCacheDir(), "selected-images").getCanonicalFile();
                    // Only picker-owned copies are disposable. Original files
                    // and synthetic diagnostic inputs must remain untouched.
                    if (file.getParentFile() == null || (!file.getParentFile().equals(imports) && !file.getParentFile().equals(images))) return null;
                    if (file.getParentFile().equals(imports) && file.getName().equals(documents().getString("active", ""))) return null;
                    removeImport(file); return null;
                }); break;
            case "activateDocument":
                io(result, "FILE_ACCESS", "Could not retain the selected document", () -> {
                    if (text(call, "path").startsWith("content:")) {
                        DocumentSources.activate(this, DocumentSources.content(text(call, "path")), Boolean.TRUE.equals(call.argument("retireLegacy"))); return null;
                    }
                    File file = importFile(text(call, "path"));
                    if (!documents().edit().putString("active", file.getName()).commit()) throw new java.io.IOException();
                    pruneImports(file); return null;
                }); break;
            case "writeDocument":
                documentIo(result, "FILE_WRITE", operation -> {
                    Uri uri = contentUri(text(call, "uri"));
                    byte[] bytes = text(call, "text").getBytes(StandardCharsets.UTF_8);
                    if (bytes.length > 8 * 1024 * 1024) throw new java.io.IOException();
                    try (OutputStream stream = getContentResolver().openOutputStream(uri, "wt")) {
                        if (stream == null) throw new java.io.IOException();
                        operation.attach(stream); operation.check(); stream.write(bytes); stream.flush(); operation.check();
                    }
                    return null;
                }); break;
            case "vaultDirectory": {
                File vault = new File(getNoBackupFilesDir(), "schoolhub-vault");
                if ((!vault.isDirectory() && !vault.mkdirs()) || !vault.setReadable(false, false) || !vault.setReadable(true, true) || !vault.setWritable(false, false) || !vault.setWritable(true, true) || !vault.setExecutable(false, false) || !vault.setExecutable(true, true)) {
                    result.error("PRIVATE_PATH", "Private storage unavailable", null); break;
                }
                result.success(vault.getAbsolutePath()); break;
            }
            case "composeEmail":
                try {
                    String uri = text(call, "uri");
                    Uri target = Uri.parse(uri);
                    if (!"mailto".equals(target.getScheme()) || uri.length() > 24000 || uri.indexOf('\r') >= 0 || uri.indexOf('\n') >= 0) throw new IllegalArgumentException();
                    startActivity(new Intent(Intent.ACTION_SENDTO, target)); result.success(null);
                } catch (Exception ignored) { result.error("MAIL_UNAVAILABLE", "No mail application is available", null); }
                break;
            case "open":
                try {
                    Uri uri = Uri.parse(text(call, "uri"));
                    if (!"https".equals(uri.getScheme()) || uri.getHost() == null || uri.getUserInfo() != null) throw new IllegalArgumentException();
                    startActivity(new Intent(Intent.ACTION_VIEW, uri)); result.success(null);
                } catch (Exception ignored) { result.error("OPEN_URI", "No browser could open this HTTPS link", null); }
                break;
            case "requestNotifications": requestNotifications(result); break;
            case "clearNotifications": getSystemService(NotificationManager.class).cancelAll(); result.success(null); break;
            case "notify": notifyTask(call, result); break;
            case "secretRead":
                io(result, "SECRET_ERROR", "Secure storage is unavailable", () -> new AndroidVault(this, "data-key".equals(text(call, "slot")) ? "data-key-v1" : "vault").read()); break;
            case "secretWrite":
                io(result, "SECRET_ERROR", "Secure storage is unavailable", () -> { new AndroidVault(this, "data-key".equals(text(call, "slot")) ? "data-key-v1" : "vault").write(text(call, "token")); return null; }); break;
            case "secretClear":
                io(result, "SECRET_ERROR", "Secure storage is unavailable", () -> { new AndroidVault(this, "data-key".equals(text(call, "slot")) ? "data-key-v1" : "vault").clear(); return null; }); break;
            default: result.notImplemented();
        }
    }
    private Map<String, Object> appearance() {
        Map<String, Object> values = new HashMap<>();
        values.put("dark", (getResources().getConfiguration().uiMode & Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES);
        values.put("sdkInt", Build.VERSION.SDK_INT);
        if (Build.VERSION.SDK_INT >= 31) values.put("accent", ((long) getColor(android.R.color.system_accent1_500)) & 0xffffffffL);
        return values;
    }
    @Override public void onConfigurationChanged(Configuration config) {
        super.onConfigurationChanged(config);
        if (channel != null) channel.invokeMethod("appearanceChanged", null);
    }
    @Override protected void onResume() {
        super.onResume();
        if (channel != null) channel.invokeMethod("appearanceChanged", null);
    }
    private void choose(MethodCall call, MethodChannel.Result result) {
        if (picker != null) { result.error("PICKER_BUSY", "Another file picker is open", null); return; }
        pickingSave = Boolean.TRUE.equals(call.argument("save"));
        pickingImage = Boolean.TRUE.equals(call.argument("image"));
        Intent intent = new Intent(pickingSave ? Intent.ACTION_CREATE_DOCUMENT : Intent.ACTION_OPEN_DOCUMENT);
        intent.addCategory(Intent.CATEGORY_OPENABLE);
        intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION);
        if (pickingSave) {
            intent.setType("application/json"); intent.putExtra(Intent.EXTRA_TITLE, "schoolhub-personal.json");
            intent.addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION);
        } else if (pickingImage) intent.setType("image/*");
        else {
            intent.setType("*/*");
            intent.putExtra(Intent.EXTRA_MIME_TYPES, new String[]{"application/json", "text/plain", "application/octet-stream"});
        }
        picker = result;
        try { startActivityForResult(intent, PICK_DOCUMENT); }
        catch (Exception ignored) { picker = null; result.error("FILE_PICKER", "The system document picker is unavailable", null); }
    }
    @Override public void onActivityResult(int code, int status, Intent data) {
        if (code != PICK_DOCUMENT || picker == null) { super.onActivityResult(code, status, data); return; }
        MethodChannel.Result result = picker; picker = null;
        if (status != RESULT_OK || data == null || data.getData() == null) { result.success(null); return; }
        Uri uri;
        try { uri = contentUri(data.getData().toString()); }
        catch (Exception ignored) { result.error("FILE_ACCESS", "A content document is required", null); return; }
        if (pickingSave) { result.success(uri.toString()); return; }
        boolean image = pickingImage;
        final int returnedFlags = data.getFlags();
        documentIo(result, "FILE_ACCESS", operation -> {
            if (!image) {
                operation.onCancel(() -> { try { DocumentSources.discard(this, uri); } catch (Exception ignored) { } });
                operation.commit(() -> {
                    try {
                        if ((returnedFlags & Intent.FLAG_GRANT_READ_URI_PERMISSION) != 0)
                            getContentResolver().takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION);
                    } catch (SecurityException ignored) { /* This provider grants access only for the current session. */ }
                });
                return uri.toString();
            }
            File folder = new File(getCacheDir(), "selected-images");
            if (!folder.isDirectory() && !folder.mkdirs()) throw new java.io.IOException();
            operation.check();
            File target = new File(folder, UUID.randomUUID().toString() + ".image");
            operation.onCancel(() -> { try { removeImport(target); } catch (Exception ignored) { } });
            copy(uri, target, 20 * 1024 * 1024, operation);
            operation.commit(() -> {
                File[] files = folder.listFiles();
                if (files != null) for (File old : files) if (!old.equals(target) && !old.delete()) throw new java.io.IOException();
            });
            return target.getCanonicalPath();
        });
    }
    private SharedPreferences documents() { return getSharedPreferences("documents", MODE_PRIVATE); }
    private static Uri contentUri(String raw) {
        Uri uri = Uri.parse(raw);
        if (!"content".equals(uri.getScheme())) throw new IllegalArgumentException();
        return uri;
    }
    private File importFile(String path) throws Exception {
        File file = new File(path).getCanonicalFile();
        if (!file.getPath().startsWith(new File(getFilesDir(), "imports").getCanonicalPath() + File.separator)) throw new SecurityException();
        return file;
    }
    private void copy(Uri uri, File target, int maximum, DocumentJobs.Token operation) throws Exception {
        operation.check();
        File temp = File.createTempFile("schoolhub-copy-", ".new", target.getParentFile());
        operation.onCancel(() -> temp.delete());
        try {
            try (InputStream input = getContentResolver().openInputStream(uri); FileOutputStream output = new FileOutputStream(temp)) {
                if (input == null) throw new java.io.IOException();
                operation.attach(input); operation.attach(output); operation.check();
                byte[] buffer = new byte[16384]; int count, total = 0;
                while ((count = input.read(buffer)) != -1) {
                    operation.check(); total += count; if (total > maximum) throw new java.io.IOException(); output.write(buffer, 0, count);
                }
                output.getFD().sync();
            }
            operation.commit(() -> { if (!temp.renameTo(target)) throw new java.io.IOException(); });
        } finally { if (temp.exists()) temp.delete(); }
    }
    private void removeImport(File file) throws Exception {
        if (file.exists() && !file.delete()) throw new java.io.IOException();
        String key = "uri:" + file.getName();
        String uri = documents().getString(key, null);
        if (!documents().edit().remove(key).commit()) throw new java.io.IOException();
        if (uri != null && !documents().getAll().containsValue(uri)) {
            try { getContentResolver().releasePersistableUriPermission(Uri.parse(uri), Intent.FLAG_GRANT_READ_URI_PERMISSION); }
            catch (SecurityException ignored) { /* No persisted grant. */ }
        }
    }
    private void pruneImports(File active) throws Exception {
        File[] files = active.getParentFile().listFiles();
        if (files == null) throw new java.io.IOException();
        for (File file : files) if (!file.equals(active)) removeImport(file);
    }
    private void requestNotifications(MethodChannel.Result result) {
        if (Build.VERSION.SDK_INT < 33 || checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) {
            result.success(getSystemService(NotificationManager.class).areNotificationsEnabled()); return;
        }
        if (permission != null) { result.error("PERMISSION_BUSY", "A permission request is already open", null); return; }
        permission = result; requestPermissions(new String[]{Manifest.permission.POST_NOTIFICATIONS}, NOTIFICATIONS);
    }
    @Override public void onRequestPermissionsResult(int code, String[] names, int[] grants) {
        if (code == NOTIFICATIONS && permission != null) {
            MethodChannel.Result result = permission; permission = null;
            result.success(grants.length > 0 && grants[0] == PackageManager.PERMISSION_GRANTED);
        } else super.onRequestPermissionsResult(code, names, grants);
    }
    private void notifyTask(MethodCall call, MethodChannel.Result result) {
        NotificationManager manager = getSystemService(NotificationManager.class);
        if ((Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) || !manager.areNotificationsEnabled()) {
            result.error("NOTIFICATION_PERMISSION_DENIED", "Notifications are disabled in Android settings", null); return;
        }
        if (Build.VERSION.SDK_INT >= 26) manager.createNotificationChannel(new NotificationChannel(REMINDERS, "SchoolHub reminders", NotificationManager.IMPORTANCE_DEFAULT));
        Intent launch = getPackageManager().getLaunchIntentForPackage(getPackageName());
        PendingIntent pending = PendingIntent.getActivity(this, 0, launch, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
        Notification.Builder builder = Build.VERSION.SDK_INT >= 26 ? new Notification.Builder(this, REMINDERS) : new Notification.Builder(this);
        builder.setSmallIcon(R.drawable.ic_notification).setContentTitle(text(call, "title")).setContentText(text(call, "body"))
            .setVisibility(Notification.VISIBILITY_PRIVATE).setStyle(new Notification.BigTextStyle().bigText(text(call, "body"))).setContentIntent(pending).setAutoCancel(true);
        manager.notify(text(call, "id").hashCode(), builder.build()); result.success(null);
    }
    @Override protected void onDestroy() {
        if (picker != null) { picker.error("CANCELLED", "Activity closed", null); picker = null; }
        if (permission != null) { permission.error("CANCELLED", "Activity closed", null); permission = null; }
        if (channel != null) channel.setMethodCallHandler(null);
        documentJobs.close(); worker.shutdownNow(); super.onDestroy();
    }
}
