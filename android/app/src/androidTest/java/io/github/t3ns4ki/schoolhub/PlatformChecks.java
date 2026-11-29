package io.github.t3ns4ki.schoolhub;

import android.app.Instrumentation;
import android.app.Activity;
import android.content.Context;
import android.os.Bundle;
import org.json.JSONObject;
import java.io.File;

/** Device-only integration checks, excluded from the distributed APK. */
public final class PlatformChecks extends Instrumentation {
    @Override public void onCreate(Bundle args) { super.onCreate(args); start(); }
    private static void check(boolean condition, String message) {
        if (!condition) throw new AssertionError(message);
    }
    @Override public void onStart() {
        Bundle result = new Bundle();
        Context context = getTargetContext();
        File folder = new File(context.getCacheDir(), "native-checks"); folder.mkdirs();
        File file = new File(folder, "schoolhub.sqlite3");
        AndroidStore store = new AndroidStore(context);
        AndroidVault vault = new AndroidVault(context, "integration-checks");
        try {
            String path = file.getPath();
            store.run(path, "init", "{}");
            store.run(path, "init", "{}");
            JSONObject empty = new JSONObject(store.run(path, "load", "{}"));
            check(empty.getJSONObject("kv").length() == 0 && empty.getJSONObject("personal").length() == 0,
                "First launch creates an empty, reopenable database");
            store.run(path, "put", "{\"language\":\"kk\",\"null\":null,\"nested\":[true,20,\"СОЧ\"]}");
            store.run(path, "personal", "{\"id\":\"school\",\"done\":true,\"note\":\"үй\",\"task\":null}");
            store.run(path, "personal", "{\"id\":\"mine\",\"done\":false,\"note\":\"\",\"task\":{\"title\":\"Read\"}}");
            JSONObject data = new JSONObject(store.run(path, "load", "{}"));
            check(data.getJSONObject("kv").getString("language").equals("kk"), "Unicode settings");
            check(data.getJSONObject("kv").isNull("null"), "JSON null");
            check(data.getJSONObject("kv").getJSONArray("nested").getString(2).equals("СОЧ"), "Nested JSON");
            check(data.getJSONObject("personal").getJSONObject("school").getBoolean("done"), "Task completion");
            check(data.getJSONObject("personal").getJSONObject("school").getString("note").equals("үй"), "Task notes");
            store.run(path, "snapshot", "{\"source\":\"demo\",\"diary\":{\"subjects\":[]}}");
            data = new JSONObject(store.run(path, "load", "{}"));
            check(!data.getJSONObject("personal").has("school") && data.getJSONObject("personal").has("mine"), "Snapshot keeps personal tasks");
            store.run(path, "clearCache", "{}");
            data = new JSONObject(store.run(path, "load", "{}"));
            check(!data.getJSONObject("kv").has("diary") && data.getJSONObject("kv").has("language"), "Cache clearing keeps settings");
            store.run(path, "deleteTask", "{\"id\":\"mine\"}");
            check(new JSONObject(store.run(path, "load", "{}")).getJSONObject("personal").length() == 0, "Delete task");
            store.run(path, "clear", "{}");
            check(new JSONObject(store.run(path, "load", "{}")).getJSONObject("kv").length() == 0, "Clear storage");
            boolean rejected = false;
            try { store.run("/sdcard/schoolhub.sqlite3", "init", "{}"); } catch (SecurityException expected) { rejected = true; }
            check(rejected, "Private storage boundary");
            vault.clear(); check(vault.read() == null, "Empty keystore");
            vault.write("synthetic-test-value-үй"); check(vault.read().equals("synthetic-test-value-үй"), "Keystore roundtrip");
            vault.clear(); check(vault.read() == null, "Keystore clear");
            result.putString("stream", "SchoolHub Android SQLite and Keystore checks passed\n");
            finish(Activity.RESULT_OK, result);
        } catch (Throwable error) {
            result.putString("stream", "Platform checks failed: " + error.getClass().getSimpleName() + ": " + error.getMessage() + "\n");
            finish(Activity.RESULT_CANCELED, result);
        } finally {
            try { vault.clear(); } catch (Exception ignored) { }
            File[] files = folder.listFiles(); if (files != null) for (File item : files) item.delete();
            folder.delete();
        }
    }
}
