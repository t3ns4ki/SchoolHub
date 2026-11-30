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
            try (Cursor secure = db.rawQuery("PRAGMA secure_delete=ON", null)) {
                if (!secure.moveToFirst() || secure.getInt(0) != 1) throw new android.database.sqlite.SQLiteException("Could not configure private storage");
            }
            if (operation.equals("init")) {
                initialize(db);
                return null;
            }
            if (operation.equals("compact")) {
                try (Cursor c = db.rawQuery("PRAGMA wal_checkpoint(TRUNCATE)", null)) { c.moveToFirst(); }
                db.execSQL("VACUUM");
                return null;
            }
            if (operation.equals("publicLoad")) {
                JSONObject kv = new JSONObject();
                try (Cursor c = db.rawQuery("SELECT key,value FROM kv WHERE key IN ('settings','workspace','lastProvider')", null)) {
                    while (c.moveToNext()) kv.put(c.getString(0), new JSONTokener(c.getString(1)).nextValue());
                }
                return new JSONObject().put("kv", kv).put("personal", new JSONObject()).toString();
            }
            if (operation.equals("hasPrivate")) {
                boolean found;
                try (Cursor c = db.rawQuery("SELECT 1 FROM kv WHERE key IN ('diary','sourcePath','notified') LIMIT 1", null)) { found = c.moveToFirst(); }
                try (Cursor c = db.rawQuery("SELECT 1 FROM personal LIMIT 1", null)) { found |= c.moveToFirst(); }
                return found ? "true" : "false";
            }
            if (operation.equals("migrationDump")) {
                JSONObject kv = new JSONObject(); org.json.JSONArray rows = new org.json.JSONArray();
                try (Cursor c = db.rawQuery("SELECT key,value FROM kv", null)) {
                    while (c.moveToNext()) kv.put(c.getString(0), new JSONTokener(c.getString(1)).nextValue());
                }
                try (Cursor c = db.rawQuery("SELECT owner,id,done,note,task FROM personal", null)) {
                    while (c.moveToNext()) {
                        if (rows.length() >= 20000) throw new IllegalArgumentException();
                        rows.put(new JSONObject().put("owner",c.getString(0)).put("id",c.getString(1))
                            .put("done",c.getInt(2)==1).put("note",c.getString(3))
                            .put("task",c.isNull(4)?JSONObject.NULL:new JSONTokener(c.getString(4)).nextValue()));
                    }
                }
                return new JSONObject().put("kv",kv).put("personalRows",rows).toString();
            }
            if (operation.equals("clearMigrated")) {
                db.beginTransaction();
                try { db.execSQL("DELETE FROM kv WHERE key IN ('diary','source','sourcePath','importedAt','notified')");
                    db.execSQL("DELETE FROM personal"); db.setTransactionSuccessful();
                } finally { db.endTransaction(); }
                return null;
            }
            if (operation.equals("load")) {
                db.beginTransactionNonExclusive();
                try {
                String owner = args.has("owner") ? args.getString("owner") : currentOwner(db);
                JSONObject kv = new JSONObject(), personal = new JSONObject();
                try (Cursor c = db.rawQuery("SELECT key, value FROM kv ORDER BY key", null)) {
                    while (c.moveToNext()) kv.put(c.getString(0), new JSONTokener(c.getString(1)).nextValue());
                }
                try (Cursor c = db.rawQuery("SELECT id, done, note, task FROM personal WHERE owner=?", new String[]{owner})) {
                    while (c.moveToNext()) {
                        JSONObject row = new JSONObject();
                        row.put("done", c.getInt(1) == 1); row.put("note", c.getString(2));
                        row.put("task", c.isNull(3) ? JSONObject.NULL : new JSONTokener(c.getString(3)).nextValue());
                        personal.put(c.getString(0), row);
                    }
                }
                String result = new JSONObject().put("kv", kv).put("personal", personal).toString();
                db.setTransactionSuccessful();
                return result;
                } finally { db.endTransaction(); }
            }
            db.beginTransactionNonExclusive();
            try {
                String owner = args.has("owner") ? args.getString("owner") : currentOwner(db);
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
                        db.execSQL("INSERT OR REPLACE INTO personal (owner,id,done,note,task) VALUES (?,?,?,?,?)",
                            new Object[]{owner, args.getString("id"), args.optBoolean("done") ? 1 : 0,
                                args.optString("note", ""), task == null || task == JSONObject.NULL ? null : jsonValue(task)});
                        break;
                    case "deleteTask":
                        db.execSQL("DELETE FROM personal WHERE owner=? AND id=? AND task IS NOT NULL", new Object[]{owner, args.getString("id")});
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
            return null;
        } finally { db.close(); }
    }
    private static Object stored(SQLiteDatabase db, String key) throws Exception {
        try (Cursor cursor = db.rawQuery("SELECT value FROM kv WHERE key=?", new String[]{key})) {
            return cursor.moveToFirst() ? new JSONTokener(cursor.getString(0)).nextValue() : null;
        }
    }
    private static String currentOwner(SQLiteDatabase db) throws Exception {
        Object source = stored(db, "source");
        if (!"bilimclass".equals(source) && !"kundelik".equals(source)) return "local";
        Object identity = stored(db, "sourcePath");
        if (!(identity instanceof String) || ((String) identity).isEmpty()) throw new IllegalStateException("Invalid cached account identity");
        if ("kundelik".equals(source)) return "kundelik:" + identity;
        String[] parts = ((String) identity).split(":", -1);
        return "bilimclass:" + (parts.length == 3 ? parts[0] + ":" + parts[1] : identity);
    }
    private static void initialize(SQLiteDatabase db) throws Exception {
        db.beginTransactionNonExclusive();
        try {
            if (db.getVersion() > 3) throw new IllegalStateException("A newer database version is required");
            db.execSQL("CREATE TABLE IF NOT EXISTS kv (key TEXT PRIMARY KEY, value TEXT NOT NULL)");
            String columns = "owner TEXT NOT NULL, id TEXT NOT NULL, done INTEGER NOT NULL DEFAULT 0, note TEXT NOT NULL DEFAULT '', task TEXT, PRIMARY KEY(owner,id)";
            boolean exists, scoped = false;
            try (Cursor table = db.rawQuery("SELECT name FROM sqlite_master WHERE type='table' AND name='personal'", null)) { exists = table.moveToFirst(); }
            if (!exists) db.execSQL("CREATE TABLE personal (" + columns + ")");
            else {
                try (Cursor info = db.rawQuery("PRAGMA table_info(personal)", null)) {
                    while (info.moveToNext()) if ("owner".equals(info.getString(1))) scoped = true;
                }
                if (!scoped) {
                    db.execSQL("CREATE TABLE personal_scoped_migration (" + columns + ")");
                    db.execSQL("INSERT INTO personal_scoped_migration(owner,id,done,note,task) SELECT CASE WHEN task IS NULL THEN ? ELSE 'local' END,id,done,note,task FROM personal", new Object[]{currentOwner(db)});
                    db.execSQL("DROP TABLE personal");
                    db.execSQL("ALTER TABLE personal_scoped_migration RENAME TO personal");
                }
            }
            db.setVersion(3); db.setTransactionSuccessful();
        } finally { db.endTransaction(); }
    }

    private static String jsonValue(Object value) {
        if (value == null || value == JSONObject.NULL) return "null";
        if (value instanceof String) return JSONObject.quote((String) value);
        return value.toString();
    }

    static boolean sameDocument(Context context, String first, String second) throws Exception {
        File imports = new File(context.getFilesDir(), "imports").getCanonicalFile();
        File a = new File(first).getCanonicalFile(), b = new File(second).getCanonicalFile();
        if (!imports.equals(a.getParentFile()) || !imports.equals(b.getParentFile())) throw new SecurityException();
        android.content.SharedPreferences documents = context.getSharedPreferences("documents", Context.MODE_PRIVATE);
        String uri = documents.getString("uri:" + a.getName(), null);
        return uri != null && uri.equals(documents.getString("uri:" + b.getName(), null));
    }

    void clearImportedCopies() throws Exception {
        android.content.SharedPreferences documents = context.getSharedPreferences("documents", Context.MODE_PRIVATE);
        // Include grants orphaned by a crash between taking permission and
        // recording the URI. This app persists grants only for owned imports.
        for (android.content.UriPermission grant : context.getContentResolver().getPersistedUriPermissions()) {
            int flags = (grant.isReadPermission() ? android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION : 0)
                | (grant.isWritePermission() ? android.content.Intent.FLAG_GRANT_WRITE_URI_PERMISSION : 0);
            if (flags == 0) continue;
            try { context.getContentResolver().releasePersistableUriPermission(grant.getUri(), flags); }
            catch (SecurityException error) {
                boolean retained = false;
                for (android.content.UriPermission remaining : context.getContentResolver().getPersistedUriPermissions()) {
                    if (remaining.getUri().equals(grant.getUri())) retained = true;
                }
                if (retained) throw error;
            }
        }
        if (!documents.edit().clear().commit()) throw new java.io.IOException();
        File[] copies = new File(context.getFilesDir(), "imports").listFiles();
        if (copies != null) for (File copy : copies) if (copy.isFile() && !copy.delete()) throw new java.io.IOException();
        File[] images = new File(context.getCacheDir(), "selected-images").listFiles();
        if (images != null) for (File image : images) if (image.isFile() && !image.delete()) throw new java.io.IOException();
    }
}
