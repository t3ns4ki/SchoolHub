package io.github.t3ns4ki.schoolhub;

import android.content.Context;
import android.database.Cursor;
import android.database.sqlite.SQLiteDatabase;
import org.json.JSONObject;
import org.json.JSONTokener;
import java.io.File;
import java.util.Iterator;

/** The same snapshot schema as the desktop backend, on Android system SQLite. */
final class AndroidStore {
    private final Context context;
    AndroidStore(Context context) { this.context = context; }

    String run(String path, String operation, String payload) throws Exception {
        if (payload.length() > 8 * 1024 * 1024) throw new IllegalArgumentException();
        File file = new File(path).getCanonicalFile();
        String canonical = file.getPath();
        if (!file.getName().equals("schoolhub.sqlite3") ||
            !(canonical.startsWith(context.getFilesDir().getCanonicalPath() + File.separator) ||
              canonical.startsWith(context.getCacheDir().getCanonicalPath() + File.separator))) {
            throw new SecurityException("Database path is not owned by this application");
        }
        File parent = file.getParentFile();
        if (parent == null || (!parent.isDirectory() && !parent.mkdirs())) throw new java.io.IOException();
        JSONObject args = new JSONObject(payload);
        SQLiteDatabase db = SQLiteDatabase.openOrCreateDatabase(file, null);
        try {
            db.enableWriteAheadLogging();
            db.setForeignKeyConstraintsEnabled(true);
            // This PRAGMA returns a row, including when assigning a value.
            // Android rejects result-producing statements passed to execSQL.
            try (Cursor timeout = db.rawQuery("PRAGMA busy_timeout=5000", null)) {
                if (!timeout.moveToFirst() || timeout.getInt(0) != 5000) {
                    throw new android.database.sqlite.SQLiteException("Could not configure database timeout");
                }
            }
            if (operation.equals("init")) {
                db.execSQL("CREATE TABLE IF NOT EXISTS kv (key TEXT PRIMARY KEY, value TEXT NOT NULL)");
                db.execSQL("CREATE TABLE IF NOT EXISTS personal (id TEXT PRIMARY KEY, done INTEGER NOT NULL DEFAULT 0, note TEXT NOT NULL DEFAULT '', task TEXT)");
                db.setVersion(1);
                return null;
            }
            if (operation.equals("load")) {
                JSONObject kv = new JSONObject(), personal = new JSONObject();
                try (Cursor c = db.rawQuery("SELECT key, value FROM kv", null)) {
                    while (c.moveToNext()) kv.put(c.getString(0), new JSONTokener(c.getString(1)).nextValue());
                }
                try (Cursor c = db.rawQuery("SELECT id, done, note, task FROM personal", null)) {
                    while (c.moveToNext()) {
                        JSONObject row = new JSONObject();
                        row.put("done", c.getInt(1) == 1); row.put("note", c.getString(2));
                        row.put("task", c.isNull(3) ? JSONObject.NULL : new JSONTokener(c.getString(3)).nextValue());
                        personal.put(c.getString(0), row);
                    }
                }
                return new JSONObject().put("kv", kv).put("personal", personal).toString();
            }
            db.beginTransactionNonExclusive();
            try {
                switch (operation) {
                    case "snapshot":
                        db.execSQL("DELETE FROM personal WHERE task IS NULL");
                        // Both operations below replace only the provided snapshot/settings keys.
                    case "put":
                        for (Iterator<String> keys = args.keys(); keys.hasNext();) {
                            String key = keys.next();
                            db.execSQL("INSERT OR REPLACE INTO kv (key,value) VALUES (?,?)",
                                new Object[]{key, jsonValue(args.get(key))});
                        }
                        break;
                    case "personal":
                        Object task = args.opt("task");
                        db.execSQL("INSERT OR REPLACE INTO personal (id,done,note,task) VALUES (?,?,?,?)",
                            new Object[]{args.getString("id"), args.optBoolean("done") ? 1 : 0,
                                args.optString("note", ""), task == null || task == JSONObject.NULL ? null : jsonValue(task)});
                        break;
                    case "deleteTask":
                        db.execSQL("DELETE FROM personal WHERE id=? AND task IS NOT NULL", new Object[]{args.getString("id")});
                        break;
                    case "clearCache":
                        db.execSQL("DELETE FROM kv WHERE key IN ('diary','source','importedAt','sourcePath')");
                        db.execSQL("DELETE FROM personal WHERE task IS NULL");
                        break;
                    case "clear":
                        db.execSQL("DELETE FROM kv"); db.execSQL("DELETE FROM personal");
                        break;
                    default: throw new IllegalArgumentException("Unknown database operation");
                }
                db.setTransactionSuccessful();
            } finally { db.endTransaction(); }
            if (operation.equals("clear") || operation.equals("clearCache")) {
                try (Cursor c = db.rawQuery("PRAGMA wal_checkpoint(TRUNCATE)", null)) { c.moveToFirst(); }
                db.execSQL("VACUUM");
                if (canonical.equals(new File(context.getFilesDir(), "schoolhub/schoolhub.sqlite3").getCanonicalPath())) {
                    clearImportedCopies();
                }
            }
            return null;
        } finally { db.close(); }
    }
    private static String jsonValue(Object value) {
        if (value == null || value == JSONObject.NULL) return "null";
        if (value instanceof String) return JSONObject.quote((String) value);
        return value.toString();
    }

    private void clearImportedCopies() {
        android.content.SharedPreferences documents = context.getSharedPreferences("documents", Context.MODE_PRIVATE);
        for (java.util.Map.Entry<String, ?> entry : documents.getAll().entrySet()) {
            if (entry.getKey().startsWith("uri:") && entry.getValue() instanceof String) {
                try {
                    context.getContentResolver().releasePersistableUriPermission(
                        android.net.Uri.parse((String) entry.getValue()), android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION);
                } catch (Exception ignored) { }
            }
        }
        documents.edit().clear().apply();
        File[] copies = new File(context.getFilesDir(), "imports").listFiles();
        if (copies != null) for (File copy : copies) if (copy.isFile()) copy.delete();
        File[] images = new File(context.getCacheDir(), "selected-images").listFiles();
        if (images != null) for (File image : images) if (image.isFile()) image.delete();
    }
}
