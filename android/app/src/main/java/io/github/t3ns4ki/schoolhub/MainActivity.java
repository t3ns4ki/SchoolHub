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
import java.security.MessageDigest;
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
            case "refreshFile":
                io(result, "FILE_ACCESS", "Could not reread the document. Select it again using Import.", () -> {
                    File file = importFile(text(call, "path"));
                    String uri = documents().getString("uri:" + file.getName(), null);
                    if (uri == null) throw new java.io.IOException();
                    copy(Uri.parse(uri), file, 5 * 1024 * 1024); return null;
                }); break;
            case "activateDocument":
                io(result, "FILE_ACCESS", "Could not retain the selected document", () -> {
                    File file = importFile(text(call, "path"));
                    documents().edit().putString("active", file.getName()).apply(); pruneImports(file); return null;
                }); break;
            case "writeDocument":
                io(result, "FILE_WRITE", "Could not save the selected document", () -> {
                    Uri uri = contentUri(text(call, "uri"));
                    byte[] bytes = text(call, "text").getBytes(StandardCharsets.UTF_8);
                    if (bytes.length > 8 * 1024 * 1024) throw new java.io.IOException();
                    try (OutputStream stream = getContentResolver().openOutputStream(uri, "wt")) {
                        if (stream == null) throw new java.io.IOException(); stream.write(bytes); stream.flush();
                    }
                    return null;
                }); break;
            case "open":
                try {
                    Uri uri = Uri.parse(text(call, "uri"));
                    if (!"https".equals(uri.getScheme()) || uri.getHost() == null || uri.getUserInfo() != null) throw new IllegalArgumentException();
                    startActivity(new Intent(Intent.ACTION_VIEW, uri)); result.success(null);
                } catch (Exception ignored) { result.error("OPEN_URI", "No browser could open this HTTPS link", null); }
                break;
            case "requestNotifications": requestNotifications(result); break;
            case "notify": notifyTask(call, result); break;
            case "secretRead":
                io(result, "SECRET_ERROR", "Secure storage is unavailable", () -> new AndroidVault(this, "vault").read()); break;
            case "secretWrite":
                io(result, "SECRET_ERROR", "Secure storage is unavailable", () -> { new AndroidVault(this, "vault").write(text(call, "token")); return null; }); break;
            case "secretClear":
                io(result, "SECRET_ERROR", "Secure storage is unavailable", () -> { new AndroidVault(this, "vault").clear(); return null; }); break;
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
        if (!image) {
            try {
                if ((data.getFlags() & Intent.FLAG_GRANT_READ_URI_PERMISSION) != 0) {
                    getContentResolver().takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION);
                }
            }
            catch (SecurityException ignored) { /* The private copy still works; a provider may require reselection after reboot. */ }
        }
        io(result, "FILE_ACCESS", "Could not read the selected document, or it exceeds the size limit", () -> {
            File folder = image ? new File(getCacheDir(), "selected-images") : new File(getFilesDir(), "imports");
            if (!folder.isDirectory() && !folder.mkdirs()) throw new java.io.IOException();
            File target = new File(folder, image ? UUID.randomUUID().toString() + ".image" : digest(uri.toString()) + ".json");
            copy(uri, target, (image ? 20 : 5) * 1024 * 1024);
            if (!image) documents().edit().putString("uri:" + target.getName(), uri.toString()).apply();
            else {
                File[] files = folder.listFiles();
                if (files != null) for (File old : files) if (!old.equals(target)) old.delete();
            }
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
    private static String digest(String value) throws Exception {
        byte[] hash = MessageDigest.getInstance("SHA-256").digest(value.getBytes(StandardCharsets.UTF_8));
        StringBuilder text = new StringBuilder(); for (byte part : hash) text.append(String.format(java.util.Locale.ROOT, "%02x", part & 255));
        return text.toString();
    }
    private void copy(Uri uri, File target, int maximum) throws Exception {
        File temp = new File(target.getParentFile(), target.getName() + ".new");
        try {
            try (InputStream input = getContentResolver().openInputStream(uri); FileOutputStream output = new FileOutputStream(temp)) {
                if (input == null) throw new java.io.IOException();
                byte[] buffer = new byte[16384]; int count, total = 0;
                while ((count = input.read(buffer)) != -1) {
                    total += count; if (total > maximum) throw new java.io.IOException(); output.write(buffer, 0, count);
                }
                output.getFD().sync();
            }
            if (!temp.renameTo(target)) throw new java.io.IOException();
        } finally { if (temp.exists()) temp.delete(); }
    }
    private void pruneImports(File active) {
        File[] files = active.getParentFile().listFiles((dir, name) -> name.endsWith(".json"));
        if (files == null) return;
        Arrays.sort(files, (a, b) -> Long.compare(b.lastModified(), a.lastModified()));
        for (int i = 5; i < files.length; i++) {
            File file = files[i]; if (file.equals(active)) continue;
            String uri = documents().getString("uri:" + file.getName(), null);
            if (uri != null) {
                try { getContentResolver().releasePersistableUriPermission(Uri.parse(uri), Intent.FLAG_GRANT_READ_URI_PERMISSION); }
                catch (Exception ignored) { }
            }
            documents().edit().remove("uri:" + file.getName()).apply(); file.delete();
        }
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
            .setStyle(new Notification.BigTextStyle().bigText(text(call, "body"))).setContentIntent(pending).setAutoCancel(true);
        manager.notify(text(call, "id").hashCode(), builder.build()); result.success(null);
    }
    @Override protected void onDestroy() {
        if (picker != null) { picker.error("CANCELLED", "Activity closed", null); picker = null; }
        if (permission != null) { permission.error("CANCELLED", "Activity closed", null); permission = null; }
        if (channel != null) channel.setMethodCallHandler(null);
        worker.shutdownNow(); super.onDestroy();
    }
}
