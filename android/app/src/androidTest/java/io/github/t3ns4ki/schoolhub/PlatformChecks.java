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
            // Identical IDs in two profiles must never cross account boundaries.
            String literal = "'; DROP TABLE personal; --";
            store.run(path, "personal", new JSONObject().put("owner", "bilimclass:school:a").put("id", literal).put("note", "Synthetic A").put("task", new JSONObject().put("title", "A")).toString());
            store.run(path, "personal", new JSONObject().put("owner", "bilimclass:school:b").put("id", literal).put("note", "Synthetic B").put("task", new JSONObject().put("title", "B")).toString());
            check(new JSONObject(store.run(path,"load","{\"owner\":\"bilimclass:school:a\"}")).getJSONObject("personal").getJSONObject(literal).getString("note").equals("Synthetic A"), "Profile A isolation and SQL bindings");
            check(new JSONObject(store.run(path,"load","{\"owner\":\"bilimclass:school:b\"}")).getJSONObject("personal").getJSONObject(literal).getString("note").equals("Synthetic B"), "Profile B isolation");
            check(new JSONObject(store.run(path,"load","{}")).getJSONObject("personal").length() == 0, "Logout local workspace isolation");
            store.run(path, "clear", "{}");
            store.run(path, "personal", new JSONObject().put("owner", "kundelik:1001").put("id", literal).put("note", "Synthetic K").toString());
            store.run(path, "personal", new JSONObject().put("owner", "bilimclass:1001").put("id", literal).put("note", "Synthetic other provider").toString());
            store.run(path, "put", "{\"source\":\"kundelik\",\"sourcePath\":\"1001\"}");
            check(new JSONObject(store.run(path,"load","{}")).getJSONObject("personal").getJSONObject(literal).getString("note").equals("Synthetic K"), "Kundelik native owner and provider isolation");
            store.run(path, "put", "{\"sourcePath\":\"1002\"}");
            check(new JSONObject(store.run(path,"load","{}")).getJSONObject("personal").length() == 0, "Kundelik account isolation");
            store.run(path, "clear", "{}");
            // Exercise an actual schema-1 database, not merely the new schema.
            store.run(path, "compact", "{}");
            check(file.delete(), "Legacy fixture replaces only the closed test database");
            android.database.sqlite.SQLiteDatabase legacy = android.database.sqlite.SQLiteDatabase.openOrCreateDatabase(file, null);
            legacy.execSQL("CREATE TABLE kv (key TEXT PRIMARY KEY,value TEXT NOT NULL)");
            legacy.execSQL("CREATE TABLE personal (id TEXT PRIMARY KEY,done INTEGER NOT NULL DEFAULT 0,note TEXT NOT NULL DEFAULT '',task TEXT)");
            legacy.execSQL("INSERT INTO kv VALUES (?,?)", new Object[]{"source", JSONObject.quote("bilimclass")});
            legacy.execSQL("INSERT INTO kv VALUES (?,?)", new Object[]{"sourcePath", JSONObject.quote("school:student:year")});
            legacy.execSQL("INSERT INTO personal VALUES (?,?,?,?)", new Object[]{"old-task",0,"Synthetic legacy","{\"title\":\"Legacy\"}"});
            legacy.execSQL("INSERT INTO personal VALUES (?,?,?,?)", new Object[]{"school-note",1,"Synthetic school note",null});
            legacy.setVersion(1); legacy.close();
            store.run(path, "init", "{}");
            check(new JSONObject(store.run(path,"load","{}")).getJSONObject("personal").has("school-note"), "Legacy school notes bind cached identity");
            check(!new JSONObject(store.run(path,"load","{}")).getJSONObject("personal").has("old-task"), "Legacy task owner is never guessed");
            check(new JSONObject(store.run(path,"load","{\"owner\":\"local\"}")).getJSONObject("personal").has("old-task"), "Legacy tasks preserved in local workspace");
            // Two private staging copies of the same SAF document preserve
            // refresh identity without overwriting the active copy pre-validation.
            File imports = new File(context.getFilesDir(), "imports"); imports.mkdirs();
            File copyA = new File(imports, "synthetic-a.json"), copyB = new File(imports, "synthetic-b.json");
            android.content.SharedPreferences docs = context.getSharedPreferences("documents", Context.MODE_PRIVATE);
            docs.edit().putString("uri:"+copyA.getName(), "content://synthetic/same").putString("uri:"+copyB.getName(), "content://synthetic/same").commit();
            check(AndroidStore.sameDocument(context,copyA.getPath(),copyB.getPath()), "SAF refresh identity survives private staging");
            docs.edit().putString("uri:"+copyB.getName(), "content://synthetic/other").commit();
            check(!AndroidStore.sameDocument(context,copyA.getPath(),copyB.getPath()), "Different SAF sources stay distinct");
            boolean outsideDocument = false;
            try { AndroidStore.sameDocument(context,copyA.getPath(),"/sdcard/unowned.json"); } catch (SecurityException expected) { outsideDocument=true; }
            check(outsideDocument,"Document identity checks private paths");
            check(AndroidStore.sameDocument(context, "content://synthetic/same", copyA.getPath()), "Direct SAF sources match legacy import identities");
            String syntheticText = "Синтетикалық тапсырма · synthetic only";
            String memoryText = DocumentSources.read(new java.io.ByteArrayInputStream(syntheticText.getBytes(java.nio.charset.StandardCharsets.UTF_8)), 1024, new DocumentJobs.Token());
            check(memoryText.equals(syntheticText), "Direct document reading preserves Kazakh UTF-8 without a staging file");
            boolean oversized = false, malformed = false, cancelledRead = false;
            try { DocumentSources.read(new java.io.ByteArrayInputStream(new byte[5]), 4, new DocumentJobs.Token()); } catch (java.io.IOException expected) { oversized = true; }
            try { DocumentSources.read(new java.io.ByteArrayInputStream(new byte[] {(byte) 0xc3, 0x28}), 4, new DocumentJobs.Token()); } catch (java.nio.charset.CharacterCodingException expected) { malformed = true; }
            DocumentJobs.Token cancelledToken = new DocumentJobs.Token(); cancelledToken.invalidate();
            try { DocumentSources.read(new java.io.ByteArrayInputStream(new byte[1]), 4, cancelledToken); } catch (java.io.IOException expected) { cancelledRead = true; }
            check(oversized && malformed && cancelledRead, "Direct document reads enforce byte, encoding and cancellation limits");
            File original = new File(folder, "synthetic-original.json");
            try (java.io.FileOutputStream output = new java.io.FileOutputStream(original)) { output.write(syntheticText.getBytes(java.nio.charset.StandardCharsets.UTF_8)); }
            try (java.io.FileOutputStream output = new java.io.FileOutputStream(copyA)) { output.write(syntheticText.getBytes(java.nio.charset.StandardCharsets.UTF_8)); }
            DocumentSources.activate(context, android.net.Uri.parse("content://synthetic/same"), false);
            check(copyA.exists(), "RAM-only mode preserves unverified legacy copies");
            DocumentSources.activate(context, android.net.Uri.parse("content://synthetic/same"), true);
            check(!copyA.exists() && original.exists(), "Retiring old copies never deletes the original user document");
            check(!docs.contains("uri:" + copyA.getName()) && !docs.getString("activeSourceHash", "").contains("content:"), "Public metadata retains no source URI after migration");
            check(original.delete(), "Synthetic original cleaned up");

            new AndroidStore(context).clearImportedCopies();
            boolean rejected = false;
            try { store.run("/sdcard/schoolhub.sqlite3", "init", "{}"); } catch (SecurityException expected) { rejected = true; }
            check(rejected, "Private storage boundary");
            vault.clear(); check(vault.read() == null, "Empty keystore");
            vault.write("synthetic-test-value-үй"); check(vault.read().equals("synthetic-test-value-үй"), "Keystore roundtrip");
            android.content.SharedPreferences encrypted = context.getSharedPreferences("integration-checks", Context.MODE_PRIVATE);
            String firstCiphertext = encrypted.getString("ciphertext", "");
            check(!firstCiphertext.contains("synthetic-test-value"), "No plaintext secret in preferences");
            vault.write("synthetic-test-value-үй");
            check(!firstCiphertext.equals(encrypted.getString("ciphertext", "")), "Fresh GCM nonce for repeated plaintext");
            encrypted.edit().putString("ciphertext", "AAAA").commit();
            boolean authenticationFailed = false;
            try { vault.read(); } catch (Exception expected) { authenticationFailed = true; }
            check(authenticationFailed, "Tampered ciphertext fails closed");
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
